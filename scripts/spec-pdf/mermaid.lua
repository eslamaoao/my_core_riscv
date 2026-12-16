-- Pandoc filter: turn ```mermaid code blocks into <pre class="mermaid">,
-- which mermaid.js (loaded by header.html) renders as a diagram.
local function escape_html(s)
  return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

function CodeBlock(block)
  if block.classes:includes("mermaid") then
    return pandoc.RawBlock("html",
      '<pre class="mermaid">\n' .. escape_html(block.text) .. '\n</pre>')
  end
end
