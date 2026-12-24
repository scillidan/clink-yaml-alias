-- Load YAML alias files into doskey for Clink.

local DIR_VAR, FILE_VAR = "CLINK_YAML_ALIAS_DIR", "CLINK_YAML_ALIAS_FILE"
local M = {}

local function trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function list_paths(spec, getenv)
    local out = {}
    spec = tostring(spec or ""):gsub("%%([^%%]+)%%", function(name)
        return getenv(name) or ""
    end)
    for raw in spec:gmatch("[^;]+") do
        local p = trim(raw)
        if p ~= "" then
            out[#out + 1] = p
        end
    end
    return out
end

local function is_dir(path)
    if path:match("^%a:[/\\]?$") then return true end
    local p = io.popen('cmd /c if exist "' .. path .. '\\" (echo d)')
    if not p then return false end
    local kind = p:read("*l")
    p:close()
    return type(kind) == "string" and kind:find("d") ~= nil
end

-- Each dir is scanned recursively in one dir /s /b call, so override order is deterministic.
local function each_yaml(dir_path, fn)
    local clean = dir_path:gsub("[/\\]+$", "")
    if is_dir(clean) then
        local p = io.popen('cmd /c dir /s /b /a-d "' .. clean .. '\\*.yaml" 2>nul')
        if p then
            for path in p:lines() do
                if path:lower():sub(-5) == ".yaml" then fn(path) end
            end
            p:close()
        end
    else
        fn(dir_path)
    end
end

-- shortcut: only *.yaml is matched; *.yml files and symlinked dirs are not followed.
-- shortcut: dir contents are scanned at load time only; Ctrl-X Ctrl-R (clink-reload) picks up new files.

-- Only \" and \\ are unescaped so Windows paths like "C:\new\test" stay intact.
local function parse_double_quoted(val)
    local i = 2
    while i <= #val do
        local c = val:sub(i, i)
        if c == "\\" then
            i = i + 2
        elseif c == '"' then
            return (val:sub(2, i - 1):gsub('\\(["\\])', "%1")), val:sub(i + 1)
        else
            i = i + 1
        end
    end
end

local function parse_single_quoted(val)
    local i, out = 2, {}
    while i <= #val do
        local c = val:sub(i, i)
        if c == "'" then
            if val:sub(i + 1, i + 1) == "'" then
                out[#out + 1] = "'"
                i = i + 2
            else
                return table.concat(out), val:sub(i + 1)
            end
        else
            out[#out + 1] = c
            i = i + 1
        end
    end
end

local function parse_value(val)
    if val == "" or val:match("^[|>][+-]?$") then
        return nil
    end
    local q = val:sub(1, 1)
    local body, rest
    if q == '"' then
        body, rest = parse_double_quoted(val)
    elseif q == "'" then
        body, rest = parse_single_quoted(val)
    else
        return trim((val:gsub("%s+#.*$", ""):gsub("^#.*$", "")))
    end
    -- Text after a closing quote must be whitespace or a comment.
    if body and (rest == "" or rest:match("^%s")) then
        return body
    end
end

local function split_pair(line)
    local s = trim(line)
    if s == "" or s:sub(1, 1) == "#" or s == "---" then
        return
    end
    local key, val
    local qk, qv = s:match('^"([^"]-)"%s*:%s*(.*)$')
    if qk then
        key, val = qk, qv
    else
        qk, qv = s:match("^'([^']-)'%s*:%s*(.*)$")
        if qk then
            key, val = qk, qv
        else
            local k, v = s:match("^([^:]+):(.*)$")
            -- YAML needs a space after ':' (or EOL), so http://... is not a pair.
            if k and v and (v == "" or v:match("^%s")) then
                key, val = trim(k), trim(v)
            end
        end
    end
    if not key or key == "" or not val then
        return
    end
    local body = parse_value(val)
    if body and body ~= "" then
        return key, body
    end
end

-- shortcut: flat "key: value" mappings only; nested keys are treated as flat keys.
function M.parse_yaml(text)
    local map = {}
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        local key, body = split_pair((line:gsub("\r$", "")))
        if key then
            map[key] = body
        end
    end
    return map
end

local function to_macro(body)
    if not body:find("%$[%*%d]") then
        return body .. " $*"
    end
    return body
end

local function load_file(file_path, setalias)
    local count = 0
    local f = io.open(file_path, "r")
    if f then
        local text = f:read("*a")
        f:close()
        for name, body in pairs(M.parse_yaml(text)) do
            if setalias(name, to_macro(body)) then
                count = count + 1
            end
        end
    end
    return count
end

local function load_list(spec, getenv, setalias, dirs_too)
    local count = 0
    for _, path in ipairs(list_paths(spec, getenv)) do
        local function load(file_path)
            count = count + load_file(file_path, setalias)
        end
        if dirs_too then
            each_yaml(path, load)
        else
            load(path)
        end
    end
    return count
end

-- Load order: CLINK_YAML_ALIAS_DIR dirs (recursive *.yaml), then CLINK_YAML_ALIAS_FILE
-- files. Later files override earlier ones.
function M.load(setalias, getenv, opts)
    setalias = setalias or os.setalias
    getenv = getenv or os.getenv
    opts = opts or {}
    local count = 0
    count = count + load_list(opts.dir_spec, getenv, setalias, true)
    count = count + load_list(opts.file_spec, getenv, setalias, false)
    return count
end

-- Expand single-line doskey aliases before other onfilterinput handlers, since
-- Clink expands doskey only after all Lua onfilterinput handlers have run.
local function expand_alias(text)
    local lines = os.resolvealias(text)
    if lines and #lines == 1 and lines[1] ~= text then
        return lines[1]
    end
end

clink.onfilterinput(expand_alias)

-- Run first regardless of script load order so earlier-loaded plugins' handlers
-- (e.g. clink-wd's `wd`) see expanded aliases. Fallback: normal registration order.
local function first_onfilterinput()
    local send = clink._internal and clink._internal._send_event_cancelable_string_inout
    if type(send) ~= "function" or not debug or not debug.getupvalue then
        return
    end
    for i = 1, 10 do
        local name, val = debug.getupvalue(send, i)
        if not name then
            break
        elseif type(val) == "table" and val._event_callbacks then
            local callbacks = val._event_callbacks.onfilterinput
            if callbacks then
                for j, c in ipairs(callbacks) do
                    if c.func == expand_alias then
                        table.insert(callbacks, 1, table.remove(callbacks, j))
                        break
                    end
                end
            end
            return
        end
    end
end

first_onfilterinput()

local dir_spec = os.getenv(DIR_VAR) or ""
local file_spec = os.getenv(FILE_VAR) or ""
if dir_spec ~= "" or file_spec ~= "" then
    M.load(nil, nil, { dir_spec = dir_spec, file_spec = file_spec })
end

return M
