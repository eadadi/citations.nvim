local M = {}

local function notify(message, level)
  vim.notify(message, level or vim.log.levels.INFO, { title = "citations.nvim" })
end

local function buffer_text(bufnr)
  return table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "\n")
end

local function offset_to_position(text, offset)
  local prefix = text:sub(1, offset)
  local row = select(2, prefix:gsub("\n", ""))
  local last_newline = prefix:match(".*\n()")
  return row, last_newline and (#prefix - last_newline + 1) or #prefix
end

local function cursor_offset(bufnr)
  local row, col = unpack(vim.api.nvim_win_get_cursor(0))
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, row - 1, false)
  local offset = col
  for _, line in ipairs(lines) do offset = offset + #line + 1 end
  return offset
end

local function is_escaped(text, position)
  local count, i = 0, position - 1
  while i > 0 and text:sub(i, i) == "\\" do
    count, i = count + 1, i - 1
  end
  return count % 2 == 1
end

local function in_comment(text, position)
  local line_start = text:sub(1, position - 1):match(".*\n()") or 1
  for i = line_start, position - 1 do
    if text:sub(i, i) == "%" and not is_escaped(text, i) then return true end
  end
  return false
end

local function matching_brace(text, open)
  local depth, i, comment = 0, open, false
  while i <= #text do
    local char = text:sub(i, i)
    if char == "\n" then
      comment = false
    elseif comment then
      -- Ignore braces in TeX comments.
    elseif char == "%" and not is_escaped(text, i) then
      comment = true
    elseif not is_escaped(text, i) then
      if char == "{" then depth = depth + 1 end
      if char == "}" then
        depth = depth - 1
        if depth == 0 then return i end
      end
    end
    i = i + 1
  end
end

local function find_citation(bufnr, target_offset)
  local text = buffer_text(bufnr)
  local wanted = target_offset
  if wanted == nil then wanted = cursor_offset(bufnr) end

  local result
  local lower_text = text:lower()
  for start_pos, command in lower_text:gmatch("()(\\[%a]*cite[%a]*%*?)") do
    local i, square = start_pos + #command, 0
    local open
    while i <= #text do
      local char = text:sub(i, i)
      if char == "%" and not is_escaped(text, i) then
        local newline = text:find("\n", i, true)
        if not newline then break end
        i = newline + 1
      elseif char == "[" then
        square = square + 1
        i = i + 1
      elseif char == "]" then
        square = math.max(0, square - 1)
        i = i + 1
      elseif char == "{" and square == 0 then
        open = i
        break
      elseif square > 0 or char:match("%s") then
        i = i + 1
      else
        break
      end
    end
    if open and not in_comment(text, start_pos) then
      local close = matching_brace(text, open)
      if close and wanted >= start_pos - 1 and wanted <= close then
        result = { start = start_pos - 1, open = open, close = close, text = text }
      end
    end
  end
  return result
end

local function citation_keys(content)
  content = content:gsub("%%[^\n]*", "")
  local keys, seen = {}, {}
  for key in content:gmatch("[^,]+") do
    key = vim.trim(key)
    if key ~= "" and not seen[key] then
      seen[key] = true
      keys[#keys + 1] = key
    end
  end
  return keys
end

local function get_references()
  local ok, files = pcall(vim.fn["vimtex#bib#files"])
  if not ok then return nil, "VimTeX is required to locate bibliography files" end

  local references, seen = {}, {}
  for _, file in ipairs(files) do
    for _, entry in ipairs(vim.fn["vimtex#parser#bib#parse"](file, {})) do
      if entry.key and not seen[entry.key] then
        seen[entry.key] = true
        local details = {}
        for field, value in pairs(entry) do
          if field ~= "key" and field ~= "type" and field ~= "source_file"
            and field ~= "source_lnum" and field ~= "unparsed_content" then
            details[#details + 1] = { field = field, value = value }
          end
        end
        table.sort(details, function(a, b) return a.field < b.field end)
        references[#references + 1] = { key = entry.key, type = entry.type, details = details }
      end
    end
  end
  if #references == 0 then return nil, "No bibliography entries found" end
  table.sort(references, function(a, b) return a.key < b.key end)
  return references
end

local function render_details(reference)
  local lines = { string.format("@%s{%s,", reference.type or "misc", reference.key) }
  if reference.missing then
    lines[#lines + 1] = "  note = {No matching bibliography entry},"
  end
  for _, item in ipairs(reference.details) do
    local value = type(item.value) == "string" and item.value or vim.inspect(item.value)
    lines[#lines + 1] = string.format("  %s = {%s},", item.field, value:gsub("\n", " "))
  end
  lines[#lines + 1] = "}"
  return lines
end

local function write_citation(bufnr, citation, keys)
  local text = buffer_text(bufnr)
  local content = text:sub(citation.open + 1, citation.close - 1)
  local indent = "\t"
  for line in content:gmatch("[^\n]+") do
    local found = line:match("^(%s*)%S")
    if found then indent = found; break end
  end

  local body = {}
  for i, key in ipairs(keys) do
    body[#body + 1] = indent .. key .. (i == #keys and "%" or ",")
  end
  local replacement = text:sub(citation.start + 1, citation.open)
    .. "\n" .. table.concat(body, "\n") .. "\n}"
  local start_row, start_col = offset_to_position(text, citation.start)
  local end_row, end_col = offset_to_position(text, citation.close)
  vim.api.nvim_buf_set_text(bufnr, start_row, start_col, end_row, end_col,
    vim.split(replacement, "\n", { plain = true }))
end

local function insert_citation(bufnr, offset, key)
  local text = buffer_text(bufnr)
  local row, col = offset_to_position(text, offset)
  vim.api.nvim_buf_set_text(bufnr, row, col, row, col,
    { "\\cite{", "\t" .. key .. "%", "}" })
end

local function preserve_view(winid, callback)
  if not vim.api.nvim_win_is_valid(winid) then return callback() end
  local view = vim.api.nvim_win_call(winid, function() return vim.fn.winsaveview() end)
  callback()
  if vim.api.nvim_win_is_valid(winid) then
    vim.api.nvim_win_call(winid, function() vim.fn.winrestview(view) end)
  end
end

local function make_finder(finders, references, included)
  return finders.new_table({
    results = references,
    entry_maker = function(reference)
      local marker = included[reference.key] and "[in] " or "[  ] "
      local title, author, year = "", "", ""
      for _, field in ipairs(reference.details) do
        if field.field == "title" then title = tostring(field.value); break end
      end
      for _, field in ipairs(reference.details) do
        if field.field == "author" then author = tostring(field.value) end
        if field.field == "year" then year = tostring(field.value) end
      end
      author = author:gsub("%s+and%s+", "; "):gsub("\n", " ")
      title = title:gsub("\n", " ")
      local display = string.format("%-5s %-42s %-26s %s", marker, reference.key, author, title)
      return {
        value = reference,
        display = display,
        ordinal = reference.key .. " " .. author .. " " .. title .. " " .. year,
      }
    end,
  })
end

local function show_picker(references, included, toggle)
  local ok, pickers = pcall(require, "telescope.pickers")
  if not ok then
    local function select_next()
      local items = vim.deepcopy(references)
      for _, item in ipairs(items) do
        item.display = (included[item.key] and "[in] " or "[  ] ") .. item.key
      end
      vim.ui.select(items, {
        prompt = "Toggle citation (cancel to finish)",
        format_item = function(item) return item.display end,
      }, function(item)
        if item then toggle(item.key); select_next() end
      end)
    end
    return select_next()
  end

  local finders = require("telescope.finders")
  local previewers = require("telescope.previewers")
  local conf = require("telescope.config").values
  local state = require("telescope.actions.state")
  local picker
  picker = pickers.new({}, {
    prompt_title = "Enter toggles citation · Esc finishes",
    finder = make_finder(finders, references, included),
    sorter = conf.generic_sorter({}),
    previewer = previewers.new_buffer_previewer({
      title = "Reference details",
      define_preview = function(self, entry)
        local bufnr = self.state.bufnr
        vim.api.nvim_buf_set_lines(bufnr, 0, vim.api.nvim_buf_line_count(bufnr), false,
          render_details(entry.value))
        vim.bo[self.state.bufnr].filetype = "bib"
      end,
    }),
    attach_mappings = function(prompt, map)
      local function toggle_selected()
        local active_picker = state.get_current_picker(prompt)
        local selected = active_picker:get_multi_selection()
        if #selected == 0 then
          local entry = state.get_selected_entry()
          if entry then selected = { entry } end
        end
        if #selected == 0 then return end
        for _, entry in ipairs(selected) do toggle(entry.value.key) end
        picker:refresh(make_finder(finders, references, included), { reset_prompt = false })
        vim.schedule(function()
          if picker.previewer and picker.prompt_bufnr
            and vim.api.nvim_buf_is_valid(picker.prompt_bufnr) then
            picker:refresh_previewer()
          end
        end)
      end
      map("i", "<CR>", toggle_selected)
      map("n", "<CR>", toggle_selected)
      return true
    end,
  })
  picker:find()
end

function M.add_citation()
  local references, err = get_references()
  if not references then return notify(err, vim.log.levels.WARN) end

  local bufnr = vim.api.nvim_get_current_buf()
  local source_win = vim.api.nvim_get_current_win()
  local citation = find_citation(bufnr)
  local insertion_offset = citation and citation.start or cursor_offset(bufnr)
  local included, ordered_keys = {}, {}
  if citation then
    for _, key in ipairs(citation_keys(citation.text:sub(citation.open + 1, citation.close - 1))) do
      included[key] = true
      ordered_keys[#ordered_keys + 1] = key
    end
  end

  local available = {}
  for _, reference in ipairs(references) do available[reference.key] = true end
  for _, key in ipairs(ordered_keys) do
    if not available[key] then
      references[#references + 1] = { key = key, missing = true, details = {} }
    end
  end
  table.sort(references, function(a, b) return a.key < b.key end)

  local function toggle(key)
    if included[key] then
      included[key] = nil
      for i, existing in ipairs(ordered_keys) do
        if existing == key then table.remove(ordered_keys, i); break end
      end
    else
      included[key] = true
      ordered_keys[#ordered_keys + 1] = key
    end
    preserve_view(source_win, function()
      local current = find_citation(bufnr, insertion_offset)
      if current and #ordered_keys == 0 then
        local text = buffer_text(bufnr)
        local start_row, start_col = offset_to_position(text, current.start)
        local end_row, end_col = offset_to_position(text, current.close)
        vim.api.nvim_buf_set_text(bufnr, start_row, start_col, end_row, end_col, {})
      elseif current then
        write_citation(bufnr, current, ordered_keys)
      elseif #ordered_keys > 0 then
        insert_citation(bufnr, insertion_offset, ordered_keys[1])
      end
    end)
  end

  show_picker(references, included, toggle)
end

function M.setup(opts)
  opts = opts or {}
  vim.api.nvim_create_user_command(opts.command or "AddCitation", M.add_citation, {})
end

return M
