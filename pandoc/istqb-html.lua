--[[
A pandoc reader for HTML that PDFToolkit derived from the tagged PDF documents of the template, see the file
`pdftoolkit/pdf-to-html.php`. It is pandoc's built-in HTML reader, except that:

1. MathML passes through verbatim instead of being converted to TeX by texmath and back.
2. The list of print pages, page breaks, and page numbers in the table of contents are dropped.
3. Headings that the document's own table of contents doesn't list are not listed in the navigation of the EPUB.
4. Structural wrappers (`Sect`, `Part`, `Div`) are flattened, so that pandoc can split chapters at headings.
5. Floats with a caption and an image become figures.
6. List labels from the PDF are kept, and lists are marked, so that reading systems add no markers of their own.

See also <https://github.com/istqborg/istqb_product_base/issues/152>.
]]

local MATHML_NAMESPACE = 'http://www.w3.org/1998/Math/MathML'
local STRUCTURAL_TYPES = { Document = true, Sect = true, Part = true, Div = true, NonStruct = true }

-- EPUB content documents are XHTML. Pandoc re-renders raw HTML with TagSoup, which minimizes empty attributes
-- (`a=""` becomes `a`), so empty attributes and PDFToolkit's data attributes are dropped. The namespace is added.
local function to_xml_math(element)
  element = element:gsub('(<[%w:-]+)([^<>]*)>', function(name, attributes)
    attributes = attributes:gsub('%s+data%-pdf%-[%w-]+="[^"]*"', ''):gsub('%s+[%w:-]+=""', '')
    return name .. attributes .. '>'
  end)
  if not element:match('^<math[^>]-%sxmlns=') then
    element = element:gsub('^<math', '<math xmlns="' .. MATHML_NAMESPACE .. '"', 1)
  end
  return element
end

-- The structure type from the PDF. Pandoc's HTML reader strips the prefix `data-` from attribute names.
local function se_type(element)
  return element.attributes and element.attributes['pdf-se-type']
end

-- Find the label of a list item: a span of type `Lbl`, possibly wrapped in an anonymous span.
local function take_label(item)
  local first = item[1]
  if not first or first.t ~= 'Plain' or #first.content ~= 1 or first.content[1].t ~= 'Span' then
    return nil
  end
  local span = first.content[1]
  if se_type(span) ~= 'Lbl' and not (#span.content == 1 and se_type(span.content[1]) == 'Lbl') then
    return nil
  end
  item:remove(1)
  return span
end

-- Move a label to the beginning of the first paragraph of a list item.
local function prepend_label(blocks, label)
  for _, block in ipairs(blocks) do
    if block.t == 'Para' or block.t == 'Plain' then
      block.content:insert(1, pandoc.Space())
      block.content:insert(1, label)
      return true
    elseif block.t == 'Div' and prepend_label(block.content, label) then
      return true
    end
  end
  return false
end

local function mark_list(list)
  for _, item in ipairs(list.content) do
    local label = take_label(item)
    if label and not prepend_label(item, label) then
      item:insert(1, pandoc.Plain { label })
    end
  end
  return pandoc.Div({ list }, { class = 'istqb-list' })
end

function Reader(input, opts)
  local html = tostring(input)
  html = html:gsub('<nav[^>]-doc%-pagelist.-</nav>', '')
  html = html:gsub('<span[^>]-%srole="doc%-pagebreak"[^>]*></span>', '')
  -- Pandoc unwraps `<aside>` and drops empty paragraphs, which can be targets of links.
  html = html:gsub('<aside([%s>])', '<div%1'):gsub('</aside>', '</div>')
  html = html:gsub('<p id="([^"]+)"[^>]*></p>', '<div id="%1"></div>')
  local targets, listed_headings, has_contents = {}, {}, false
  for target in html:gmatch('href="#([^"]+)"') do
    targets[target] = true
  end
  for target in html:gmatch('<li[^>]-data%-pdf%-se%-type="TOCI"[^>]*>%s*<a[^>]-href="#([^"]+)"') do
    listed_headings[target] = true
    has_contents = true
  end
  local elements = {}
  html = html:gsub('<math[%s>].-</math>', function(element)
    table.insert(elements, to_xml_math(element))
    return ('<span class="istqb-mathml" id="istqb-mathml-%d"></span>'):format(#elements)
  end)

  local document = pandoc.read(html, 'html', opts)
  document = document:walk {
    Span = function(span)
      if span.classes:includes('istqb-mathml') then
        local index = tonumber(span.identifier:match('^istqb%-mathml%-(%d+)$'))
        return pandoc.RawInline('html', elements[index])
      end
    end,
    -- Drop page numbers after the entries in the table of contents and in the lists of tables and figures.
    Link = function(link)
      if se_type(link) == 'Reference' then
        local content = pandoc.Inlines {}
        for index, inline in ipairs(link.content) do
          content:insert(inline)
          if inline.t == 'Span' and se_type(inline) == 'Link' then
            local rest = pandoc.utils.stringify(pandoc.Inlines { table.unpack(link.content, index + 1) })
            if rest:match('^%s*[%w]*%s*$') then
              link.content = content
              return link
            end
          end
        end
      end
    end,
    -- List only the headings from the document's own table of contents in the navigation of the EPUB.
    Header = function(header)
      if has_contents and not listed_headings[header.identifier] then
        header.classes:insert('unlisted')
        return header
      end
    end,
  }
  document = document:walk {
    BulletList = mark_list,
    OrderedList = mark_list,
    Div = function(div)
      if se_type(div) == 'Aside' then
        local caption, content, has_image = nil, pandoc.Blocks {}, false
        for _, block in ipairs(div.content) do
          if block.t == 'Div' and se_type(block) == 'Caption' and caption == nil then
            caption = block.content
          else
            content:insert(block)
            block:walk { Image = function() has_image = true end }
          end
        end
        if caption ~= nil and has_image then
          return pandoc.Figure(content, { long = caption }, { id = div.identifier })
        end
        return div.content
      elseif STRUCTURAL_TYPES[se_type(div)] or (div.identifier ~= '' and #div.content == 0) then
        if div.identifier ~= '' and targets[div.identifier] then
          return pandoc.Blocks { pandoc.Div({}, { id = div.identifier }) } .. div.content
        end
        return div.content
      end
    end,
  }
  return document
end
