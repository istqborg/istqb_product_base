-- A pandoc filter for HTML documents: the title of the document is only used as the title of the web page, since the
-- document typesets its title on its landing page. Otherwise, pandoc would typeset the title once more.
function Meta(meta)
  if meta.title ~= nil then
    meta.pagetitle = meta.title
    meta.title = nil
    return meta
  end
end
