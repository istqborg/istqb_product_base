--[[
A pandoc reader for HTML that PDFToolkit derived from the tagged PDF documents of the template, see the file
`pdftoolkit/pdf-to-html.php`. It is pandoc's built-in HTML reader, except that:

1. MathML passes through verbatim instead of being converted to TeX by texmath and back.
2. The list of print pages, page breaks, and page numbers in the table of contents are dropped.
3. Headings that the document's own table of contents doesn't list are not listed in the navigation of the EPUB.
4. Structural wrappers (`Sect`, `Part`, `Div`) are flattened, so that pandoc can split chapters at headings.
5. Floats with a caption and an image become figures, with the label inline in the caption.
6. A first table row with a single header cell that spans all columns becomes the caption of the table. This is how
   latex-lab tags the captions of `longtable`s, see <https://github.com/latex3/tagging-project/issues/1764>. Tables
   that already have a caption are left alone.
7. List labels from the PDF are kept, and lists are marked, so that reading systems add no markers of their own.
8. Labels such as section numbers in the table of contents are separated from the following text by a space.
9. Centered paragraphs stay centered: pandoc drops the attributes of paragraphs, so they are wrapped in a `div`.
10. Parts that the template marks with structure classes (`istqb-…`) in HTML mode keep their classes, so that the
    stylesheet can style them, and table cells with a background color get the color as their class. See section
    "HTML mode" in the class istqb.
11. Code contains only text: pandoc would otherwise split code with nested elements, such as a superscript, into
    several pieces with the same identifier. Duplicate identifiers are dropped.
12. Paragraphs that are targets of links, such as the paragraph with the image of a figure, keep their identifiers
    as empty spans at their start, because pandoc drops the attributes of paragraphs.
13. Links to web addresses without a scheme, such as `www.example.org` from the field `url` of a BibTeX entry, get
    the scheme `https://`. Otherwise, they would be relative links to missing files.

See also <https://github.com/istqborg/istqb_product_base/issues/152>.
]]

local MATHML_NAMESPACE = 'http://www.w3.org/1998/Math/MathML'
local STRUCTURAL_TYPES = { Document = true, Sect = true, Part = true, Div = true, NonStruct = true }
local CELL_COLOR_CLASSES = { istqbbluetableheader = true, istqbgreentableheader = true }

-- Whether an element has a structure class from the template, see the class istqb.
local function has_template_class(element)
  for _, class in ipairs(element.classes or {}) do
    if class:match('^istqb%-') then
      return true
    end
  end
  return false
end

-- Give table cells whose contents are marked with a background color the color as their class.
local function color_cells(tbl)
  local function color_rows(rows)
    for _, row in ipairs(rows) do
      for _, cell in ipairs(row.cells) do
        cell.contents = cell.contents:walk {
          Span = function(span)
            for _, class in ipairs(span.classes) do
              if CELL_COLOR_CLASSES[class] then
                if not cell.attr.classes:includes(class) then
                  cell.attr.classes:insert(class)
                end
                return span.content
              end
            end
          end,
        }
      end
    end
  end
  color_rows(tbl.head.rows)
  for _, body in ipairs(tbl.bodies) do
    color_rows(body.head)
    color_rows(body.body)
  end
  color_rows(tbl.foot.rows)
  return tbl
end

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

-- Insert a space after a label that is directly followed by text, e.g. a section number in the table of contents.
local function separate_labels(inlines)
  local result = pandoc.Inlines {}
  for index, inline in ipairs(inlines) do
    result:insert(inline)
    local following = inlines[index + 1]
    if inline.t == 'Span' and se_type(inline) == 'Lbl' and following and following.t ~= 'Space' then
      local text = pandoc.utils.stringify(inline)
      if not text:match('%s$') then
        result:insert(pandoc.Space())
      end
    end
  end
  return result
end

-- Turn a first table row with a single header cell that spans all columns into the caption of the table.
local function caption_from_first_row(tbl)
  local rows = tbl.head.rows
  if #rows < 1 or #rows[1].cells ~= 1 or #tbl.caption.long > 0 then
    return tbl
  end
  local cell = rows[1].cells[1]
  if cell.col_span ~= #tbl.colspecs then
    return tbl
  end
  tbl.caption.long = cell.contents
  rows:remove(1)
  tbl.head.rows = rows
  return tbl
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
  local targets, listed_headings, has_contents = {}, {}, false
  for target in html:gmatch('href="#([^"]+)"') do
    targets[target] = true
  end
  -- Pandoc unwraps `<aside>` and drops empty paragraphs, which can be targets of links.
  html = html:gsub('<aside([%s>])', '<div%1'):gsub('</aside>', '</div>')
  html = html:gsub('<p id="([^"]+)"[^>]*></p>', '<div id="%1"></div>')
  -- Pandoc also drops the identifiers of other paragraphs, e.g. of the paragraph with the image of a figure, which
  -- latex-lab makes the target of links to the figure. Keep those that are targets as empty spans.
  html = html:gsub('(<p%f[%s][^>]-%sid="([^"]+)"[^>]*>)', function(open, id)
    if targets[id] then
      return open .. ('<span id="%s"></span>'):format(id)
    end
  end)
  html = html:gsub('(<p [^>]-class="center"[^>]*>.-</p>)', '<div class="center">%1</div>')
  html = html:gsub('(<code[%s>][^>]*>?)(.-)(</code>)', function(open, inner, close)
    return open .. inner:gsub('<[^>]+>', '') .. close
  end)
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
      -- The HTML is derived from a single PDF document, so a link that is neither a fragment nor has a scheme can't
      -- refer to a file of the document: it is a web address without a scheme.
      local target = link.target
      if target ~= '' and not target:match('^#') and not target:match('^%a[%w+.-]*:') then
        link.target = (target:match('^//') and 'https:' or 'https://') .. target
      end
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
      return link
    end,
    Inlines = separate_labels,
    Table = function(tbl)
      return color_cells(caption_from_first_row(tbl))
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
          -- latex-lab tags the caption as a label followed by a paragraph; put the label into the paragraph.
          local first = caption[1]
          if first and first.t == 'Plain' and #first.content == 1 and se_type(first.content[1]) == 'Lbl' then
            local rest = pandoc.Blocks { table.unpack(caption, 2) }
            if prepend_label(rest, first.content[1]) then
              caption = rest
            end
          end
          return pandoc.Figure(content, { long = caption }, { id = div.identifier })
        end
        return div.content
      elseif has_template_class(div) then
        return nil
      elseif STRUCTURAL_TYPES[se_type(div)] or (div.identifier ~= '' and #div.content == 0) then
        if div.identifier ~= '' and targets[div.identifier] then
          return pandoc.Blocks { pandoc.Div({}, { id = div.identifier }) } .. div.content
        end
        return div.content
      end
    end,
  }
  -- Drop duplicate identifiers, keeping the first one.
  local identifiers = {}
  local function deduplicate(element)
    if element.identifier and element.identifier ~= '' then
      if identifiers[element.identifier] then
        element.identifier = ''
        return element
      end
      identifiers[element.identifier] = true
    end
  end
  document = document:walk { Block = deduplicate, Inline = deduplicate }
  return document
end
