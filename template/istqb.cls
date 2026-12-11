\NeedsTeXFormat{LaTeX2e}
\ProvidesClass{istqb}[2026/12/09 2.0.0 LaTeX class for ISTQB Documents]

% Fonts
\LoadClass[10pt]{article}
\usepackage{fontspec}
\setsansfont[Ligatures=TeX, Scale=1.0]{TeX Gyre Heros}
\renewcommand*\familydefault{\sfdefault}
\usepackage{unicode-math}
\setmathfont{TeX Gyre Termes Math}
%% Like with the T1-encoded fonts in version 1.2.2 of this class, only expand the fonts and never shrink them, so that the
%% lines break at the same places.
\usepackage[shrink=0]{microtype}
\DisableLigatures[-]{family=tt*}

% Page layout
%% Page geometry
\RequirePackage{geometry}
\ExplSyntaxOn
\tl_new:N \g_istqb_geometry_tl
\tl_gset:Nn
  \g_istqb_geometry_tl
  {
    left = 1in,
    right = 1in,
    top = 1.75in,
    headheight = 0.6in,
    headsep = 0.5in,
    footskip = 0in,
  }
\exp_args:NV
  \geometry
  \g_istqb_geometry_tl
\ExplSyntaxOff

%% Landscape content
\ExplSyntaxOn
\cs_new_protected:Npn
  \istqblandscapebegin
  {
    \group_begin:
    \paperwidth = \pageheight
    \paperheight = \pagewidth
    \edef \Gm@restore@org { \Gm@restore }
    \exp_args:NV
      \newgeometry
      \g_istqb_geometry_tl
    \fancyhfoffset [ L ] { 0pt }
    \fancyhfoffset [ R ] { 0pt }
    \pagewidth = \paperwidth
    \pageheight = \paperheight
  }
\cs_new_protected:Npn
  \istqblandscapeend
  {
    \clearpage
    \group_end:
    \restoregeometry
  }
\ExplSyntaxOff

%% Paragraphs and text alignment
\raggedbottom  % Do not try to equalize the number of lines on a page by increasing vertical spaces.
\RequirePackage{ragged2e}
\RaggedRight  % Do not try to justify text by increasing horizontal spaces.
\usepackage{parskip}  % Put half of line height between paragraphs.
\sloppy  % Prevent overfull lines.

%% Header and Footer
\RequirePackage{fancyhdr}
\pagestyle{fancy}
\fancyhf{}

%%% Header
\ExplSyntaxOn
\tl_new:N \g_istqb_schema_tl
\tl_new:N \g_istqb_level_tl
\tl_new:N \g_istqb_title_tl
\tl_new:N \g_istqb_code_tl
\tl_new:N \g_istqb_logo_tl
\tl_new:N \g_istqb_organization_tl
\tl_gset:Nn
  \g_istqb_logo_tl
  { istqb-logo-default }
\tl_gset:Nn
  \g_istqb_organization_tl
  { ISTQB® }
%%% Build the title of the document from the metadata: the organization and the schema on the first line, and the level,
%%% the title with the code, and the type on the second line. The title is typeset in the header of the pages and it is
%%% also the title of the PDF document, see below.
%%%
%%% #1: token list variable to set, #2: command applied to each part of the title (e.g. \mbox),
%%% #3: separator between the two lines of the title
\tl_new:N \l__istqb_title_tl
\tl_new:N \l__istqb_title_line_tl
\cs_new_protected:Nn
  \__istqb_title_put_part:nn
  {
    \tl_if_empty:nF
      { #2 }
      {
        \tl_if_empty:NF
          \l__istqb_title_line_tl
          {
            \tl_put_right:Nn
              \l__istqb_title_line_tl
              { ~ }
          }
        \tl_put_right:Nn
          \l__istqb_title_line_tl
          { #1 { #2 } }
      }
  }
\cs_generate_variant:Nn
  \__istqb_title_put_part:nn
  { nV, ne }
\cs_new_protected:Nn
  \__istqb_title_put_line:n
  {
    \tl_if_empty:NF
      \l__istqb_title_line_tl
      {
        \tl_if_empty:NF
          \l__istqb_title_tl
          {
            \tl_put_right:Nn
              \l__istqb_title_tl
              { #1 }
          }
        \tl_put_right:NV
          \l__istqb_title_tl
          \l__istqb_title_line_tl
        \tl_clear:N
          \l__istqb_title_line_tl
      }
  }
\cs_new_protected:Nn
  \istqb_title_set:Nnn
  {
    \tl_clear:N
      \l__istqb_title_tl
    \tl_clear:N
      \l__istqb_title_line_tl
    % Organization and schema
    \__istqb_title_put_part:nV
      { #2 }
      \g_istqb_organization_tl
    \__istqb_title_put_part:nV
      { #2 }
      \g_istqb_schema_tl
    \__istqb_title_put_line:n
      { #3 }
    % Level, title (code), and type
    \__istqb_title_put_part:nV
      { #2 }
      \g_istqb_level_tl
    \tl_if_empty:NF
      \g_istqb_title_tl
      {
        \__istqb_title_put_part:nV
          { #2 }
          \g_istqb_title_tl
        \tl_if_empty:NF
          \g_istqb_code_tl
          {
            \__istqb_title_put_part:ne
              { #2 }
              { ( \exp_not:V \g_istqb_code_tl ) }
          }
      }
    \__istqb_title_put_part:nV
      { #2 }
      \g_istqb_type_tl
    \__istqb_title_put_line:n
      { #3 }
    \tl_set_eq:NN
      #1
      \l__istqb_title_tl
  }
\tl_new:N \l_istqb_header_title_tl
\lhead{%
  \fontsize{9}{10.8}\selectfont
  \kern 0.1in
  \istqb_title_set:Nnn
    \l_istqb_header_title_tl
    { \mbox }
    { \\ \leavevmode \kern 0.1in }
  \tl_use:N
    \l_istqb_header_title_tl
}
\rhead{%
  \includegraphics[height=\headheight]{\g_istqb_logo_tl}%
}
\ExplSyntaxOff
\renewcommand{\headrule}{%
  \kern -0.1in
  \leavevmode
  \kern 0.05in
  \vbox to 0pt
  {%
    \makebox[\dimexpr(\headwidth - 0.05in)]{%
      \leavevmode\leaders\hrule height 0.4pt\hfill\kern0pt
    }%
    \vss
  }%
}

%%% Footer
\renewcommand{\footrulewidth}{0pt}
\PassOptionsToPackage{table}{xcolor}
\RequirePackage{xcolor}
\RequirePackage{tcolorbox}
\tcbset{
  istqb/footer/upper/.style={
    boxrule=0.75pt,
    colframe=black!25!white,
    colback=white,
    left=0.08in,
    right=8pt,
    top=3pt,
    bottom=3pt,
    before skip=\baselineskip,
    after skip=\topskip,
    left skip=-8pt,
    right skip=-8pt,
    boxsep=0pt,
    arc=0mm,
    outer arc=0mm,
  },
  istqb/footer/lower/.style={
    istqb/footer/upper,
    left skip=0pt,
    after skip=1.75\topskip,
  }
}
\RequirePackage{lastpage}  % Before the last page is known, `\lastpage@lastpage` expands to `??`, see below.
\ExplSyntaxOn
\tl_new:N \g_istqb_version_tl
\tl_new:N \g_istqb_date_tl
\tl_new:N \g_istqb_release_tl
\tl_new:N \g_istqb_footer_tl
\tl_gset:Nn
  \g_istqb_footer_tl
  {
    \begin{tcolorbox}[istqb/footer/upper]
      \fontsize{9}{10.8}\selectfont
      \begin{minipage}{0.4\linewidth}
      \mbox{\g_istqb_version_tl{}~\g_istqb_release_tl}
      \end{minipage}
      \begin{minipage}{0.2\linewidth}
      \centering
      \int_set:Nn
        \l_tmpa_int
        { \thepage }
      \str_if_eq:VnTF
        \lastpage@lastpage
        { ?? }
        {
          \int_set:Nn
            \l_tmpb_int
            { 999 }
        }
        {
          \int_set:Nn
            \l_tmpb_int
            { \lastpage@lastpage }
        }
      \mbox
        {
          \istqbpagename
          {}~
          \int_use:N
            \l_tmpa_int
          {}~
          \istqboutofname
          {}~
          \int_use:N
            \l_tmpb_int
        }
      \end{minipage}
      \begin{minipage}{0.4\linewidth}
      \hfill
      \mbox{\g_istqb_date_tl}
      \end{minipage}~
      \fontsize{6}{12}\selectfont
      \textcopyright{}~\istqborgname
    \end{tcolorbox}
  }
\box_new:N \l_istqb_footer_box
\AtBeginDocument
  {
    \cs_generate_variant:Nn
      \vbox_set:Nn
      { NV }
    \vbox_set:NV
      \l_istqb_footer_box
      \g_istqb_footer_tl
    %%%% Ensure that the footer is always the 0.8in from the bottom of the page regardless of its contents.
    \tl_gput_right:Nn
      \g_istqb_geometry_tl
      {
        bottom = \dimexpr( 0.8in + \box_ht_plus_dp:N \l_istqb_footer_box ),
      }
    \exp_args:NV
      \newgeometry
      \g_istqb_geometry_tl
    \cfoot
      {
        \tl_use:N \g_istqb_footer_tl
      }
  }
\ExplSyntaxOff

% Graphics
\RequirePackage{graphicx}
\graphicspath{{.}{./img}{./istqb_product_base/img/}}  % Look for images first in ./, then in ./img/ and ./istqb_product_base/img/.
\setkeys{Gin}{width = \columnwidth, keepaspectratio}  % By default, typeset images to maximum width.

% Tables and Figures
\RequirePackage{float}
\floatplacement{figure}{H}  % Prevent tables and figures from floating.
\floatplacement{table}{H}

% Lists of Tables and Figures
%% Place lists into the Table of Contents.
\PassOptionsToPackage{nottoc}{tocbibind}
\RequirePackage{tocbibind}
%% Number the sections.
\renewcommand{\listoftables}{\begingroup\tocsection\tocfile{\listtablename}{lot}\endgroup}
\renewcommand{\listoffigures}{\begingroup\tocsection\tocfile{\listfigurename}{lof}\endgroup}

% Table of Contents
\setcounter{tocdepth}{3}  % Show level 1 up to level 3 of headings.
\setcounter{section}{-1}  % Start sections from 0.
%% In the table of contents and in the lists of tables and figures, section numbers, titles, and page numbers are only
%% separated by boxes and leaders, which produce no space characters in tagged PDF. Assistive technology and text
%% extraction would then read e.g. "0.1Dictionary of basic terms6". A space character of zero width separates them.
\AddToHook{contentsline/number/after}{\pdffakespace}
\AddToHook{contentsline/page/before}{\pdffakespace}
\newcommand\istqbtableofcontents{%
  \clearpage
  \phantomsection
  \currentpdfbookmark{\contentsname}{istqbtoc}%
  \tableofcontents
}

% Bibliography
\RequirePackage{csquotes}
%% With LuaTeX, the package csquotes adds an extra space after opening quotation marks to the text of tagged PDFs.
%% Disable the production of space characters for the marker glue, as suggested by @u-fischer in
%% <https://github.com/latex3/tagging-project/issues/1041#issuecomment-3536771210>.
\ExplSyntaxOn
\FirstAidNeededT
  { csquotes }
  { sty }
  { 2026-05-19~v5.2p~context-sensitive~quotations~(JAW) }
  {
    \cs_set:Npn
      \csq@setmarker@open
      {
        \penalty \@M
        \tag_spacechar_off:
        \hskip - \csq@themarker \relax
        \hskip \csq@themarker \relax
        \tag_spacechar_on:
      }
  }
\ExplSyntaxOff
\PassOptionsToPackage{style=iso-authoryear}{biblatex}
\RequirePackage{biblatex}
%% Give web addresses without a scheme, such as `www.example.org`, the scheme `https://`. Otherwise, links to them would
%% be relative links to files rather than links to web pages, in PDF as well as in HTML and EPUB.
\DeclareSourcemap{%
  \maps[datatype=bibtex]{%
    \map{%
      \step[fieldsource=url, notmatch=\regexp{\A[a-zA-Z][a-zA-Z0-9+.-]*:}, final]%
      \step[fieldsource=url, match=\regexp{\A}, replace={https://}]%
    }%
  }%
}
\urlstyle{same}
\setlength\bibitemsep{0.5\baselineskip}

%% Citation style for ISTQB documents, based on the macros from the standard library `authoryear.cbx`.
\renewbibmacro*{cite:labeldate+extradate}{%
  \iffieldundef{version}
    {%
      \iffieldundef{labelyear}
        {}
        {\printtext[bibhyperref]{\printlabeldateextra}}%
    }
    {\printtext[bibhyperref]{v\printfield[default]{version}}}}

%% Bibliographic categories
\DeclareBibliographyCategory{cited}
\AtEveryCitekey{\addtocategory{cited}{\thefield{entrykey}}}

%% Formatting of Glossary References
\DeclareFieldFormat{glossary-references-url}{\url{#1}}
\DeclareBibliographyDriver{glossary-references}{%
  \printfield[noformat]{title}%
  \setunit{\addcolon\space}%
  \printfield[glossary-references-url]{url}%
}
\defbibenvironment{glossary-references}
  {\begin{itemize}}
  {\end{itemize}}
  {\item}

%% Bibliographic notes
\defbibnote{skip}{}
\defbibnote{web-pages}{%
  \emph{\istqbwebpagespostnote}%
}
\defbibnote{glossary-references}{%
  \par
  \istqbglossaryreferencesprenote
  :%
}

%% Bibliographic filters
\defbibfilter{standards}{type=report and category=cited}
\defbibfilter{istqb-documents}{type=misc and keyword=istqb and category=cited}
\defbibfilter{glossary-references}{type=online and keyword=glossary}
\defbibfilter{books}{type=book and category=cited}
\defbibfilter{articles}{type=article and category=cited}
\defbibfilter{web-pages}{type=online and category=cited}
\defbibfilter{further-reading}{not type=online and not keyword=glossary and not category=cited}

%% Reference printing
\ExplSyntaxOn
\cs_new_protected:Npn
  \printistqbbibliography
  {
    \nocite
      { * }
    \section
      { \istqbrefname }
    \label
      { section:references }
    \group_begin:
    \defbibheading
      { bibliography }
      {
        \group_begin:
        \normalfont
        \mdseries
        \fontsize
          { 14 }
          { 16.8 }
        \selectfont
        ##1
        \group_end:
      }
    \printbibliography
      [
        filter = standards,
        title = \istqbstandardsname,
        postnote = skip,
      ]
    \printbibliography
      [
        filter = istqb-documents,
        title = \istqbdocumentsname,
        postnote = skip,
      ]
    \group_begin:
      \cs_set:Npn
        \blx@driver
        ##1
        {
          \csuse
            { blx@bbx@glossary-references }
        }
      \printbibliography
        [
          env = glossary-references,
          filter = glossary-references,
          title = \istqbglossaryreferencesname,
          prenote = glossary-references,
          postnote = skip,
        ]
    \group_end:
    \printbibliography
      [
        filter = books,
        title = \istqbbooksname,
        postnote = skip,
      ]
    \printbibliography
      [
        filter = articles,
        title = \istqbarticlesname,
        postnote = skip,
      ]
    \printbibliography
      [
        filter = web-pages,
        title = \istqbwebpagesname,
        postnote = web-pages,
      ]
    \group_end:
    \bool_if:NT
      \g_istqb_further_reading_bool
      {
        \group_begin:
        \defbibheading
          { bibliography }
          {
            \section
              { ##1 }
            \label
              { section:further-reading }
          }
        \printbibliography
          [
            filter = further-reading,
            title = \istqbfurtherreadingname,
          ]
      }
    \group_end:
  }
\ExplSyntaxOff

% HTML mode
%% HTML and EPUB documents are derived from tagged PDF documents, see the files `pdftoolkit/pdf-to-html.php` and
%% `pandoc/istqb-html.lua`. The script `template.py` compiles these PDF documents separately from the PDF documents for
%% printing, and it defines `\istqbhtmlmode` before the class is loaded. In this HTML mode, the PDF documents omit
%% parts that make no sense in HTML and EPUB, such as the index, and structure classes mark the parts of the documents
%% that HTML and EPUB style. PDFToolkit passes the structure classes on to HTML as the attribute `class`. In PDF, they
%% only carry the placement that the structures which use them have anyway. Otherwise, the layout is the same as for
%% printing.
\ExplSyntaxOn
\bool_new:N \g_istqb_html_mode_bool
\cs_if_exist:NT
  \istqbhtmlmode
  { \bool_gset_true:N \g_istqb_html_mode_bool }
\bool_if:NT
  \g_istqb_html_mode_bool
  {
    \clist_map_inline:nn
      {
        istqb-landing-page,
        istqb-landing-title,
        istqb-hands-on-objective,
        istqb-objectives,
        istqb-traceability-matrix,
      }
      {
        \tagpdfsetup
          { role/new-attribute = { #1 } { /O /Layout /Placement /Block } }
      }
    \clist_map_inline:nn
      {
        istqbbluetableheader,
        istqbgreentableheader,
      }
      {
        \tagpdfsetup
          { role/new-attribute = { #1 } { /O /Layout /Placement /Inline } }
      }
  }
%%% In HTML mode, tag the following paragraphs as a `Div` with a structure class.
\cs_new_protected:Nn
  \istqb_tag_div_begin:n
  {
    \bool_if:NT
      \g_istqb_html_mode_bool
      {
        \par
        \tag_struct_begin:n
          {
            tag = Div,
            attribute-class = #1,
          }
      }
  }
\cs_new_protected:Nn
  \istqb_tag_div_end:
  {
    \bool_if:NT
      \g_istqb_html_mode_bool
      {
        \par
        \tag_struct_end:
      }
  }
%%% Give a table cell a background color. In HTML mode, also tag its contents as a `Span` with the color as its structure
%%% class.
\cs_new_protected:Nn
  \istqb_colored_cell:nn  % #1: color, #2: contents
  {
    \cellcolor { #1 }
    \bool_if:NTF
      \g_istqb_html_mode_bool
      {
        \mode_leave_vertical:
        \UseTaggingSocket { inline/begin }
          {
            tag = Span,
            attribute-class = #1,
          }
        #2
        \UseTaggingSocket { inline/end }
      }
      { #2 }
  }
\ExplSyntaxOff

% Landing Page
\ExplSyntaxOn
\tl_new:N \g_istqb_type_tl
\tl_new:N \g_istqb_compatibility_tl
\seq_new:N \g_istqb_third_parties_seq
\prop_new:N \g_istqb_third_party_logos_prop
\RequirePackage{graphbox}
%%% To implement keys such as `align`, the package graphbox wraps every image into a `\parbox`. latex-lab tags the `\parbox`
%%% as an empty structure after the image, which ends the paragraph with the image: e.g., the second logo of a third party
%%% on the landing page wouldn't be centered in HTML and EPUB derived from the tagged PDF. Unless an image uses a key of
%%% graphbox, we include it without the wrapper, which has the same dimensions as the image.
\cs_new:Npn \__istqb_graphbox_settings:
  {
    \Gin@box@align \Gin@box@hsmash \Gin@box@hshift \Gin@box@vshift
    \Gin@box@lmargin \Gin@box@rmargin \Gin@box@tmargin \Gin@box@bmargin
    \legacy_if:nT { Gin@box@hide } { hide }
    \legacy_if:nT { Gin@box@vsmash } { vsmash }
  }
\tl_const:Ne \c__istqb_graphbox_defaults_tl { \__istqb_graphbox_settings: }
\tl_new:N \l__istqb_graphbox_settings_tl
\cs_new_eq:NN \__istqb_graphbox_setfile:nnn \Gin@setfile
\cs_set_protected:Npn \Gin@setfile #1#2#3
  {
    \tl_set:Ne \l__istqb_graphbox_settings_tl { \__istqb_graphbox_settings: }
    \tl_if_eq:NNTF \l__istqb_graphbox_settings_tl \c__istqb_graphbox_defaults_tl
      { \old@box@Gin@setfile {#1} {#2} {#3} }
      { \__istqb_graphbox_setfile:nnn {#1} {#2} {#3} }
  }
%%% For the same reason, we don't use the key `align = c` of graphbox for the logos of third parties. Instead, we move each
%%% logo by the same amount as `align = c` does: down by half its height and up by 0.580645161ex.
\cs_new_protected:Nn
  \istqb_center_logo_vertically:n
  {
    \raisebox
      { \dim_eval:n { 0.580645161ex - 0.5 \height } }
      { #1 }
  }
\newcommand
  \istqblandingpage
  {
    \thispagestyle
      { empty }
    \group_begin:
    \parskip=0pt
    \centering
    \istqb_tag_div_begin:n { istqb-landing-page }
    \leavevmode
    \par
    \istqb_tag_div_begin:n { istqb-landing-title }
    \normalfont
    \bfseries
    \fontsize { 24 } { 28.8 } \selectfont
    \tl_if_empty:NF
      \g_istqb_schema_tl
      {
        \g_istqb_schema_tl
        \\
      }
    \tl_if_empty:NF
      \g_istqb_level_tl
      {
        \g_istqb_level_tl
        \\
      }
    \tl_if_empty:NF
      \g_istqb_title_tl
      {
        \g_istqb_title_tl
        \tl_if_empty:NF
          \g_istqb_code_tl
          {
            {}~(\g_istqb_code_tl)
          }
        \\
      }
    \g_istqb_type_tl
    \par
    \istqb_tag_div_end:
    \vfill \vfill
    \normalfont
    \itshape
    \fontsize { 18 } { 21.6 } \selectfont
    \g_istqb_version_tl
    \tl_if_empty:NF
      \g_istqb_compatibility_tl
      {
        \par \vfill \vfill
        \normalfont
        \fontsize { 18 } { 21.6 } \selectfont
        \g_istqb_compatibility_tl
      }
    \par \vfill \vfill \vfill \vfill
    \leaders \vrule width \textwidth \vskip 1pt
    \par \vspace { 0.2in }
    \normalfont
    \fontsize { 18 } { 21.6 } \selectfont
    \istqborgname
    \par \vspace { 0.3in }
    \leaders \vrule width \textwidth \vskip 1pt
    \par \vfill \vfill
    % The alternative texts of logos say whose logos they are, e.g. "Logo of International Software Testing Qualifications
    % Board", where "Logo of" is given by the language definition.
    \includegraphics
      [ height = 1.2in, alt = { \istqblogoofname \c_space_tl \istqborgname } ]
      { \g_istqb_logo_tl }
    \seq_if_empty:NTF
      \g_istqb_third_parties_seq
      { \par \vfill \vfill \vfill \vfill \vfill \vfill }
      {
        % Display third party organization(s)
        \par \vfill \vfill
        \leaders \vrule width \textwidth \vskip 1pt
        \par \vspace { 0.2in }
        \normalfont
        \fontsize { 18 } { 21.6 } \selectfont
        \int_compare:nNnTF
          { \seq_count:N \g_istqb_third_parties_seq } = { 1 }
          {
            % A single third party organization
            \istqbprovidedbysingularname
            {}~
            \seq_get_left:NN
              \g_istqb_third_parties_seq
              \l_tmpa_tl
            \tl_use:N
              \l_tmpa_tl
          }
          {
            % Several third party organizations
            \istqbprovidedbypluralname
            \par \vfill
            \exp_last_unbraced:NNo
              \seq_use:Nnnn
              \g_istqb_third_parties_seq
              {
                { \g_istqb_list_delimiter_two_tl }
                { \g_istqb_list_delimiter_many_tl }
                { \g_istqb_list_delimiter_last_tl }
              }
          }
        \par \vspace { 0.3in }
        \vfill \vfill
        % Display logo(s) of third party organization(s)
        \seq_clear:N
          \l_tmpa_seq
        \seq_map_inline:Nn
          \g_istqb_third_parties_seq
          {
            \prop_get:NnNT
              \g_istqb_third_party_logos_prop
              { ##1 }
              \l_tmpa_tl
              {
                \tl_set:Nx
                  \l_tmpb_tl
                  {
                    \exp_not:N \istqb_center_logo_vertically:n
                      {
                        \exp_not:N \includegraphics
                          [
                            width = 2in,
                            height = 0.4in,
                            alt = { \exp_not:N \istqblogoofname \c_space_tl \exp_not:n { ##1 } },
                          ]
                          { \l_tmpa_tl }
                      }
                  }
                \seq_put_right:NV
                  \l_tmpa_seq
                  \l_tmpb_tl
              }
          }
        \seq_use:Nn
          \l_tmpa_seq
          { \qquad }
        \par
      }
    \par
    \istqb_tag_div_end:
    \group_end:
    \clearpage
  }
\ExplSyntaxOff

% Headings
\ExplSyntaxOn
\int_new:N
  \g_istqb_previous_heading_level_int
\int_gset:Nn
  \g_istqb_previous_heading_level_int
  { 0 }
\cs_new_protected:Npn
  \istqbupdateheadinglevel
  #1
  {
    \int_if_zero:VF
      \g_istqb_previous_heading_level_int
      {
        % Encourage page breaks before sections, unless the section directly follows another heading
        \legacy_if:nF
          { @nobreak }
          { \penalty -2000 }
        % Discourage page breaks between sections and subsections in TOC
        \int_compare:nT
          { \g_istqb_previous_heading_level_int < #1 }
          { \addtocontents { toc } { \nopagebreak } }
        % Encourage page breaks between subsections and sections in TOC
        \int_compare:nT
          { \g_istqb_previous_heading_level_int > #1 }
          { \addtocontents { toc } { \pagebreak[0] } }
        % Directly after another heading, the above writes to TOC would allow a page break between the headings
        \legacy_if:nT
          { @nobreak }
          { \nobreak }
      }
    \int_gset:Nn
      \g_istqb_previous_heading_level_int
      { #1 }
  }
\cs_generate_variant:Nn
  \int_if_zero:nF
  { VF }
\ExplSyntaxOff
%% Sections, subsections, and subsubsections
%%% We customize the heading templates of the LaTeX kernel, which produce tagged PDF, rather than use the package
%%% titlesec, whose commands `\titleformat`, `\titlespacing`, and `\titlelabel` are not supported with tagging. The
%%% heading templates are only available with `\DocumentMetadata`, which the script template.py adds to TeX files.
%%% See also <https://github.com/istqborg/istqb_product_base/issues/152#issuecomment-5715946481>.
\ExplSyntaxOn
\msg_new:nnnn
  { istqb }
  { missing-heading-templates }
  {
    The~class~istqb~requires~the~heading~templates~of~the~LaTeX~kernel,~which~are~only~available~with~
    \iow_char:N\\DocumentMetadata.
  }
  {
    Typeset~the~document~with~the~command~"istqb-template~compile-tex-to-pdf",~which~adds~
    \iow_char:N\\DocumentMetadata~automatically.
  }
\cs_if_exist:NF
  \ParseLaTeXeHeading
  {
    \msg_fatal:nn
      { istqb }
      { missing-heading-templates }
  }
\ExplSyntaxOff
%%% Units of vertical space before and after headings, taken from the package titlesec.
\newskip\istqbbeforetitleunit
\istqbbeforetitleunit=1ex\@plus.3ex\@minus.06ex
\newskip\istqbaftertitleunit
\istqbaftertitleunit=1ex\@plus.1ex
%%% The package parskip subtracts \parskip from the vertical space that titlesec adds before and after headings, but it
%%% doesn't patch the heading templates. Therefore, we subtract \parskip from the vertical space ourselves. In version 1.2.2
%%% of this class, where framed headings were drawn by the package tcolorbox inside headings typeset by the package
%%% titlesec, \parskip was subtracted twice from the vertical space around framed headings and the frames were followed
%%% by the depth of a strut in the text font (3.6pt), which we add to the vertical space after framed headings. Like in
%%% version 1.2.2, we also don't add interline glue above and below framed headings and we add an empty vertical space
%%% after the headings, so that \addvspace in the following material doesn't absorb the space after the headings.
%%%
%%% We reported the missing support for the heading templates in parskip in
%%% <https://github.com/FrankMittelbach/fmitex-parskip/issues/6>. If parskip or the heading templates start to subtract
%%% \parskip themselves, the vertical space around all headings shrinks by \parskip. Then, remove one subtraction of
%%% \parskip from each `before-vspace` and `after-vspace` below (for section and subsection, change `\parskip * 2` to
%%% `\parskip`; for subsubsection and paragraph, remove `- \parskip`) and the one in the question headings of the theme
%%% istqb/sample-exam/questions.
\newskip\istqbafterframedtitleadjustment
\istqbafterframedtitleadjustment=3.6pt
\newcommand\istqbframedheadingend{\vskip\z@\nointerlineskip\@afterheading}
%%% Frames around sections and subsections.
\newdimen\istqbheadinglinewidth
\newdimen\istqbheadingwidth
\newcommand\istqbheadingframe[3]{% #1: rule width, #2: space above the heading text, #3: heading material
  \begingroup
  \setlength\fboxrule{#1}%
  \setlength\fboxsep{0pt}%
  % The heading templates reduce \linewidth by the left and right margins of the heading. In our headings, these
  % margins are inside the frame, which spans the whole \hsize.
  \setlength\istqbheadinglinewidth{\dimexpr\linewidth - 2\fboxrule\relax}%
  \setlength\istqbheadingwidth{\dimexpr\hsize - 2\fboxrule\relax}%
  \setbox\z@\vbox{%
    \hsize\istqbheadingwidth
    \linewidth\istqbheadinglinewidth
    \parindent\z@
    \parskip\z@skip
    \vspace*{#2}%
    % Like titlesec, use a strut, so that the height of the frame does not depend on the letters in the heading. The
    % heading material ends the paragraph, so we can't also add a strut after it.
    \strut#3%
  }%
  % Make the frame span the whole \hsize, although the lines in the heading are shorter.
  \wd\z@\istqbheadingwidth
  % Like titlesec, make the depth of the last line in the heading at least the depth of a strut.
  \ifdim\dp\z@<\dp\strutbox
    \dp\z@\dp\strutbox
  \fi
  \fbox{\box\z@}%
  \endgroup
  % Like titlesec and tcolorbox in version 1.2.2 of this class, don't add interline glue above the framed heading.
  \lineskiplimit\maxdimen
  \lineskip\z@
}
\EditInstance{heading}{section}{
  placement = top,
  % Unlike `placement = top`, don't use the page style plain on the first page of a section.
  placement-start-code = \clearpage\global\@topnum\z@,
  placement-end-code = \istqbframedheadingend,
  before-vspace = 0pt,
  after-vspace = \istqbaftertitleunit * 47 / 20 - \parskip * 2 + \istqbafterframedtitleadjustment,
  heading-decls = \normalfont\bfseries\fontsize{16}{19.2}\selectfont,
  heading-format = \istqbheadingframe{0.95pt}{0.05in}{#1},
}
\EditInstance{headformat}{section}{
  left-margin = 0.08in,
  right-margin = 0.2in,
  separator-b = \hspace{0.3em},
}
\EditInstance{heading}{subsection}{
  placement-end-code = \istqbframedheadingend,
  before-vspace = \istqbbeforetitleunit * 11 / 2 - \parskip * 2,
  after-vspace = \istqbaftertitleunit * 23 / 10 - \parskip * 2 + \istqbafterframedtitleadjustment,
  heading-decls = \normalfont\mdseries\fontsize{14}{16.8}\selectfont,
  heading-format = \istqbheadingframe{0.63pt}{0.035in}{#1},
}
\EditInstance{headformat}{subsection}{
  left-margin = 0.08in,
  right-margin = 0.2in,
  separator-b = \hspace{0.3em},
}
\EditInstance{heading}{subsubsection}{
  before-vspace = \istqbbeforetitleunit * 13 / 4 - \parskip,
  after-vspace = \istqbaftertitleunit - \parskip,
  heading-decls = \normalfont\mdseries\fontsize{12}{14.4}\selectfont,
}
\EditInstance{headformat}{subsubsection}{
  separator-b = \hspace{0.5em},
}
%%% Like the units above, the vertical space before paragraph headings is evaluated in the font of the preamble, as it
%%% was in the package titlesec, rather than in the font of the document text, as it would be in the heading templates.
%%% For the subtraction of \parskip, see <https://github.com/FrankMittelbach/fmitex-parskip/issues/6> and the comment
%%% above.
\newskip\istqbbeforeparagraphskip
\istqbbeforeparagraphskip=3.25ex\@plus1ex\@minus.2ex
\EditInstance{heading}{paragraph}{
  before-vspace = \istqbbeforeparagraphskip - \parskip,
}
%%% Paragraph headings such as "Keywords" are tagged one level below the preceding heading of a section, e.g. as `H2`
%%% in a section, rather than always as `H4`, so that the levels of headings don't skip. Assistive technology uses
%%% the levels to navigate documents, and accessibility checkers such as DAISY Ace report skipped levels.
\ExplSyntaxOn
\AddToHook
  { cmd / paragraph / before }
  {
    \exp_args:Nne
      \AssignStructureRole
      { sec / 4 / title }
      {
        H
        \int_eval:n
          {
            \int_min:nn
              { \g_istqb_previous_heading_level_int + 1 }
              { 6 }
          }
      }
  }
\ExplSyntaxOff
%%% Document commands
\ExplSyntaxOn
\tl_new:N \g_istqb_current_chapter_name_tl
\tl_new:N \g_istqb_current_section_name_tl
\tl_new:N \g_istqb_current_subsection_name_tl
\newcommand\istqbsection[1]{
  \istqbupdateheadinglevel{1}
  \section{#1}
  \tl_gset:Nn
    \g_istqb_current_chapter_name_tl
    { #1 }
}
\newcommand\istqbsubsection[1]{
  \istqbupdateheadinglevel{2}
  \subsection{#1}
  \tl_gset:Nn
    \g_istqb_current_section_name_tl
    { #1 }
}
\newcommand\istqbsubsubsection[1]{
  \istqbupdateheadinglevel{3}
  \subsubsection{#1}
  \tl_gset:Nn
    \g_istqb_current_subsection_name_tl
    { #1 }
}
\ExplSyntaxOff
\newcommand\istqbunnumberedsection[1]{%
  \istqbupdateheadinglevel{1}%
  \section*{#1}%
  \markboth{#1}{#1}%
  \addcontentsline{toc}{section}{#1}%
}
\newcommand\istqbunnumberedsubsection[1]{%
  \istqbupdateheadinglevel{2}%
  \subsection*{#1}%
  \addcontentsline{toc}{subsection}{#1}%
}
\newcommand\istqbunnumberedsubsubsection[1]{%
  \istqbupdateheadinglevel{3}%
  \subsubsection*{#1}%
  \addcontentsline{toc}{subsubsection}{#1}%
}

%% Appendices
\newcounter{istqbappendix}
\RequirePackage{xparse}
\newenvironment{istqbappendices}{%
  \begingroup
  \DeclareCommandCopy\istqboldsection\section
  \RenewDocumentCommand\section{sm}{%
    \stepcounter{istqbappendix}%
    \IfBooleanTF
      {##1}%
      {\istqboldsection*{\istqbappendixname~\Alph{istqbappendix}~--~##2}}%
      {\istqboldsection{\istqbappendixname~\Alph{istqbappendix}~--~##2}}%
  }%
  \renewcommand\istqbunnumberedsection[1]{%
    \istqbupdateheadinglevel{1}%
    \section*{##1}%
    \markboth{\istqbappendixname~\Alph{istqbappendix}~--~##1}%
             {\istqbappendixname~\Alph{istqbappendix}~--~##1}%
    \addcontentsline{toc}{section}{\istqbappendixname~\Alph{istqbappendix}~--~##1}%
  }%
}{%
  \setcounter{istqbappendix}{0}%
  \endgroup
}

% Objectives
%% Formatting of objective lists
\ExplSyntaxOn
\newenvironment
  { istqb objectives }
  {
    \cs_gset:cpn
      { istqb objective }
      ##1##2
      {
        \par
        \kern -0.03in
        %% Unlike `\enspace`, which is a kern, unbreakable glue of the same width gives a space in the tagged text.
        \paragraph
          { ##1 \nobreak \hskip 0.5em \relax ##2 }
        \par
        \leavevmode
      }
  }
  {
    \par
    \kern 0.12in
  }
%%% Rows are separated rather than terminated by `\\`. Otherwise, the code that runs after the last subobjective
%%% would start a new row, which would be empty but still present in the tagged PDF.
\bool_new:N
  \g_istqb_first_subobjective_bool
\dim_new:N
  \g_istqb_subobjective_strut_dim
\newenvironment
  { istqb subobjectives }
  {
    \bool_gset_true:N
      \g_istqb_first_subobjective_bool
    \cs_gset:cpn
      { istqb subobjective }
      ##1##2
      {
        \bool_if:NTF
          \g_istqb_first_subobjective_bool
          {
            \bool_gset_false:N
              \g_istqb_first_subobjective_bool
          }
          { \\[0.07in] }
        ##1 & ##2
      }
    \LTpre=0.08in
    \LTpost=0.12in
    \istqb_tag_div_begin:n { istqb-objectives }
    \begin
      { longtable }
      { @{} p{1in} @{} p{\dimexpr(\linewidth - 1in)} @{} }
  }
  {
    \dim_gset:Nn
      \g_istqb_subobjective_strut_dim
      { \box_ht:N \@arstrutbox + \box_dp:N \@arstrutbox }
    \bool_if:NF
      \g_istqb_first_subobjective_bool
      { \\[0.07in] }
    \end
      { longtable }
    \istqb_tag_div_end:
    \istqb_negative_skip_after_last_subobjective:
  }
%%% Before rows were separated rather than terminated, the code after the last learning objective started an empty
%%% row. This function reproduces its vertical space after the table, so that the layout stays the same.
\cs_new_protected:Nn
  \istqb_skip_after_learning_subobjectives:
  {
    \par
    \kern \g_istqb_subobjective_strut_dim
  }
\cs_new:Nn
  \istqb_negative_skip_after_last_subobjective:
  {
    \par
    \kern -0.2in
  }
\ExplSyntaxOff

%% Hands-on objectives
\RequirePackage{tcolorbox}
\tcbuselibrary{breakable}
\tcbset{
  istqb/hands-on-objective/.style={
    breakable,
    boxrule=0.4pt,
    colframe=black,
    colback=white,
    coltitle=black,
    colbacktitle=white,
    fonttitle=\normalfont\bfseries,
    titlerule=0pt,
    arc=0mm,
    outer arc=0mm,
    boxsep=0pt,
    left=5pt,
    right=5pt,
    top=0pt,
    bottom=10pt,
    lefttitle=5pt,
    righttitle=5pt,
    toptitle=10pt,
    bottomtitle=10pt,
    before skip=10pt,
    % Reproduce the vertical space after the box in version 1.2.2 of this class, which used the package mdframed.
    after skip=12pt,
  }
}
\newtcolorbox{istqbhandsonobjectivesection}[1][]{istqb/hands-on-objective, #1}
\ExplSyntaxOn
\AddToHook
  { env / istqbhandsonobjectivesection / before }
  { \istqb_tag_div_begin:n { istqb-hands-on-objective } }
\AddToHook
  { env / istqbhandsonobjectivesection / after }
  { \istqb_tag_div_end: }
\ExplSyntaxOff

%% Learning objectives
\RequirePackage{longtable}
\ExplSyntaxOn
\newcounter
  { istqb learning objective }
  [ section ]
\newcounter
  { istqb learning subobjective }
  [ istqb learning objective ]
\seq_new:N \g_istqb_learning_objective_chapter_numbers_seq
\prop_new:N \g_istqb_learning_objective_chapter_names_prop
\prop_new:N \g_istqb_learning_objective_subchapter_numbers_prop
\seq_new:N \l_istqb_learning_objective_subchapter_numbers_seq
\prop_new:N \g_istqb_learning_objective_subchapter_names_prop
\newenvironment
  { istqb learning objectives }
  {
    \seq_gput_right:Nx
      \g_istqb_learning_objective_chapter_numbers_seq
      { \thesection }
    \prop_gput:NxV
      \g_istqb_learning_objective_chapter_names_prop
      { \thesection }
      \g_istqb_current_chapter_name_tl
    \cs_gset:cpn
      { istqb learning objective }
      ##1
      {
        \stepcounter
          { istqb learning objective }
        \use:c
          { istqb objective }
          {
            \thesection
            .
            \use:c
              { the istqb learning objective }
          }
          { ##1 }
        \prop_gput:Nxn
          \g_istqb_learning_objective_subchapter_names_prop
          {
            \thesection
            .
            \use:c
              { the istqb learning objective }
          }
          { ##1 }
        \seq_put_right:Nx
          \l_istqb_learning_objective_subchapter_numbers_seq
          {
            \use:c
              { the istqb learning objective }
          }
      }
  }
  {
    \clist_set_from_seq:NN
      \l_tmpa_clist
      \l_istqb_learning_objective_subchapter_numbers_seq
    \prop_gput:NxV
      \g_istqb_learning_objective_subchapter_numbers_prop
      { \thesection }
      \l_tmpa_clist
    \setcounter
      { istqb learning objective }
      { 0 }
  }
\cs_generate_variant:Nn
  \prop_gput:Nnn
  { Nxn, NxV }
\tl_new:N \g_istqb_prefix_tl
\tl_gset:Nn \g_istqb_prefix_tl { ?? }
\prop_new:N \g_istqb_learning_objective_numbers_prop
\seq_new:N \g_istqb_learning_objective_numbers_seq
\prop_new:N \g_istqb_learning_objective_names_prop
\prop_new:N \g_istqb_learning_objective_k_levels_prop
\tl_new:N \l_istqb_current_learning_objective_text_tl
\regex_const:Nn \c_istqb_learning_objective_regex { ^\((K[0-9])\):?\ +(.+)$ }
\regex_const:Nn \c_istqb_hands_on_objective_regex { ^\((H[0-9])\):?\ +(.+)$ }
\newenvironment
  { istqb learning subobjectives }
  {
    \seq_gclear:N
      \g_istqb_learning_objective_numbers_seq
    \cs_gset:cpn
      { istqb learning subobjective }
      ##1
      {
        \stepcounter
          { istqb learning subobjective }
        \use:c
          { istqb subobjective }
          {
            \tl_use:N
              \g_istqb_prefix_tl
            -
            \thesection
            .
            \use:c
              { the istqb learning objective }
            .
            \use:c
              { the istqb learning subobjective }
          }
          { ##1 }
        \tl_set:Nn
          \l_istqb_current_learning_objective_text_tl
          { ##1 }
        \regex_replace_once:NnNTF
          \c_istqb_learning_objective_regex
          {
            \c{prop_gput:Nxn}
              \c{g_istqb_learning_objective_k_levels_prop}
              \cB\{ \c { the section } . \c { the istqb learning objective } . \c { the istqb learning subobjective } \cE\}
              \cB\{ \1 \cE\}
            \c{prop_gput:Nxn}
              \c{g_istqb_learning_objective_names_prop}
              \cB\{ \c { the section } . \c { the istqb learning objective } . \c { the istqb learning subobjective } \cE\}
              \cB\{ \2 \cE\}
          }
          \l_istqb_current_learning_objective_text_tl
          {
            \tl_use:N
              \l_istqb_current_learning_objective_text_tl
          }
          {
            \msg_error:nnV
              { istqb }
              { malformed-learning-objective }
              \l_istqb_current_learning_objective_text_tl
          }
        \seq_gput_right:Nx
          \g_istqb_learning_objective_numbers_seq
          {
            \use:c
              { the istqb learning subobjective }
          }
      }
  }
  {
    \clist_set_from_seq:NN
      \l_tmpa_clist
      \g_istqb_learning_objective_numbers_seq
    \prop_gput:NxV
      \g_istqb_learning_objective_numbers_prop
      {
        \thesection
        .
        \use:c
          { the istqb learning objective }
      }
      \l_tmpa_clist
    \setcounter
      { istqb learning subobjective }
      { 0 }
  }
\msg_new:nnn
  { istqb }
  { malformed-learning-objective }
  {
    Learning~objective~"#1"~is~not~in~the~expected~format~"(K?)~OBJECTIVE".
  }
\ExplSyntaxOff

% Index
\RequirePackage{imakeidx}
\makeindex[columns=2, columnsep=1cm, noautomatic]
\indexsetup{firstpagestyle=fancy}
%%% The index makes no sense in HTML and EPUB, which have no page numbers, see section "HTML mode" above. The index is a
%%% numbered section, so we still increment the number of sections, so that the following sections keep their numbers.
\ExplSyntaxOn
\bool_if:NT
  \g_istqb_html_mode_bool
  {
    \RenewDocumentCommand
      \printindex
      { o }
      { \stepcounter { section } }
  }
\ExplSyntaxOff
%% Ensure that the index is numbered and part of the table of contents.
\renewcommand\imki@indexlevel{\section}
%% Remove spaces between indexed items.
\RequirePackage{etoolbox}
\apptocmd\theindex{\let\indexspace=\relax}{}{\PatchFailed}

% Hyperlinks
\PassOptionsToPackage{hidelinks, bookmarksnumbered}{hyperref}
\RequirePackage{hyperref}
%% PDF/UA-2 requires the title of the document in the metadata. We use the same title as in the header of the pages, see
%% `\istqb_title_set:Nnn`.
\ExplSyntaxOn
\tl_new:N \l_istqb_pdf_title_tl
\AddToHook
  { begindocument }
  {
    \istqb_title_set:Nnn
      \l_istqb_pdf_title_tl
      { \use:n }
      { ~ }
    \tl_if_empty:NF
      \l_istqb_pdf_title_tl
      {
        \exp_args:Ne
          \hypersetup
          { pdftitle = { \exp_not:V \l_istqb_pdf_title_tl } }
      }
  }
\ExplSyntaxOff

% Tables
%% We typeset tables with the packages longtable and xltabular, which are compatible with tagging.
%% See also <https://github.com/istqborg/istqb_product_base/issues/152#issuecomment-5715946481>.
\RequirePackage{xcolor}
\definecolor{istqbgraytableheader}{HTML}{D9D9D9}
\definecolor{istqbbluetableheader}{HTML}{B5C5E5}
\definecolor{istqbgreentableheader}{HTML}{C5E0B3}
\RequirePackage{longtable}
\RequirePackage{xltabular}
\ExplSyntaxOn
\tl_new:N \l_istqb_table_tl
\tl_new:N \l_istqb_table_end_tl
\bool_new:N \g_istqb_table_multiline_row_bool
%%% The distance of the baseline from the top and the bottom of a row with a single line of text and the distance of the
%%% first baseline from the top of a row with several lines of text, see `\istqb_table:nnnnn`.
\dim_const:Nn \c_istqb_table_row_height_dim { 10.6pt }
\dim_const:Nn \c_istqb_table_row_depth_dim { 5.4pt }
\dim_const:Nn \c_istqb_table_first_line_height_dim { 9.4pt }
\tl_new:N \l_istqb_table_caption_tl
\tl_new:N \l_istqb_table_label_tl
\tl_new:N \l_istqb_table_header_tl
\tl_new:N \l_istqb_table_body_tl
\seq_new:N \l_istqb_table_rows_seq
\keys_define:nn
  { istqb / table }
  {
    caption .tl_set:N = \l_istqb_table_caption_tl,
    label .tl_set:N = \l_istqb_table_label_tl,
  }
%%% In tagged PDF, the package longtable doesn't forget the cells that multi-row cells span from one table to the next,
%%% so that the cells would be missing from the structure of the following tables. Therefore, we forget these cells
%%% before and after each of our tables ourselves.
\cs_new_protected:Nn
  \istqb_table_clear_tagging_cell_data:
  { \UseTaggingSocket { tbl/init/celldata } }
%%% In tagged PDF, LaTeX gives table cells their attributes, such as the scope of header cells and the number of rows
%%% and columns that cells span, through attribute classes (`/C`). That is valid, but the PDF Accessibility Checker
%%% (PAC) and Adobe Acrobat ignore attribute classes, so PAC reports each header cell as "Table header cell has no
%%% associated subcells", see <https://github.com/latex3/tagging-project/issues/1734>. Therefore, we also write the
%%% attributes of table cells directly on the structure elements (`/A`). We keep the attribute classes, so that tools
%%% that use them, such as PDFToolkit, aren't affected. If the internals of the package tagpdf change, we do nothing.
\tl_new:N \l__istqb_tag_attribute_classes_tl
\tl_new:N \l__istqb_tag_attribute_class_tl
\tl_new:N \l__istqb_tag_attribute_entry_tl
\tl_new:N \l__istqb_tag_attributes_tl
\tl_new:N \l__istqb_tag_existing_attributes_tl
\str_new:N \l__istqb_tag_attribute_entry_str
\seq_new:N \l__istqb_tag_attribute_classes_seq
\int_new:N \l__istqb_tag_attributes_int
\cs_new_protected:Nn
  \__istqb_tag_add_table_attributes:n  % #1: the number of a structure element
  {
    \prop_get:cnNT
      { g__tag_struct_ #1 _prop }
      { C }
      \l__istqb_tag_attribute_classes_tl
      {
        % Collect the attributes of the attribute classes of the structure element that belong to tables.
        \tl_clear:N
          \l__istqb_tag_attributes_tl
        \int_zero:N
          \l__istqb_tag_attributes_int
        \tl_remove_all:Nn
          \l__istqb_tag_attribute_classes_tl
          { [ }
        \tl_remove_all:Nn
          \l__istqb_tag_attribute_classes_tl
          { ] }
        \seq_set_split:NnV
          \l__istqb_tag_attribute_classes_seq
          { / }
          \l__istqb_tag_attribute_classes_tl
        \seq_map_inline:Nn
          \l__istqb_tag_attribute_classes_seq
          {
            \tl_set:Ne
              \l__istqb_tag_attribute_class_tl
              { / \tl_trim_spaces:n { ##1 } }
            \prop_get:NVNT
              \g__tag_attr_entries_prop
              \l__istqb_tag_attribute_class_tl
              \l__istqb_tag_attribute_entry_tl
              {
                \str_set:NV
                  \l__istqb_tag_attribute_entry_str
                  \l__istqb_tag_attribute_entry_tl
                \str_remove_all:Nn
                  \l__istqb_tag_attribute_entry_str
                  { ~ }
                \str_if_in:NnT
                  \l__istqb_tag_attribute_entry_str
                  { /O/Table }
                  {
                    \tl_put_right:Ne
                      \l__istqb_tag_attributes_tl
                      { \c_space_tl << \exp_not:V \l__istqb_tag_attribute_entry_tl >> }
                    \int_incr:N
                      \l__istqb_tag_attributes_int
                  }
              }
          }
        % Add the attributes to the existing attributes of the structure element, if any.
        \int_compare:nNnT
          { \l__istqb_tag_attributes_int } > { 0 }
          {
            \prop_get:cnNTF
              { g__tag_struct_ #1 _prop }
              { A }
              \l__istqb_tag_existing_attributes_tl
              {
                \tl_remove_once:Nn
                  \l__istqb_tag_existing_attributes_tl
                  { [ }
                \tl_remove_once:Nn
                  \l__istqb_tag_existing_attributes_tl
                  { ] }
                \prop_gput:cne
                  { g__tag_struct_ #1 _prop }
                  { A }
                  {
                    [
                      \exp_not:V \l__istqb_tag_existing_attributes_tl
                      \exp_not:V \l__istqb_tag_attributes_tl
                    ]
                  }
              }
              {
                \prop_gput:cne
                  { g__tag_struct_ #1 _prop }
                  { A }
                  {
                    \int_compare:nNnT { \l__istqb_tag_attributes_int } > { 1 } { [ }
                    \exp_not:V \l__istqb_tag_attributes_tl
                    \int_compare:nNnT { \l__istqb_tag_attributes_int } > { 1 } { ] }
                  }
              }
          }
      }
  }
\hook_gput_code:nnn
  { begindocument }
  { istqb }
  {
    \bool_lazy_and:nnT
      { \cs_if_exist_p:N \__tag_struct_write_obj:n }
      { \prop_if_exist_p:N \g__tag_attr_entries_prop }
      {
        \cs_gset_eq:NN
          \__istqb_tag_original_struct_write_obj:n
          \__tag_struct_write_obj:n
        \cs_gset_protected:Npn
          \__tag_struct_write_obj:n
          #1
          {
            \__istqb_tag_add_table_attributes:n { #1 }
            \__istqb_tag_original_struct_write_obj:n { #1 }
          }
      }
  }
%%% Whether tables are typeset in a box, such as in a question of a sample exam or in a cell of another table, where
%%% they can't break across pages anyway. The packages longtable and xltabular don't work there: in a box that is later
%%% unpacked, the penalties of a longtable confuse the output routine, which loses the following text, and a longtable
%%% in a cell of another table loops forever.
\bool_new:N \l_istqb_table_in_box_bool
%%% The package longtable redefines the command `\caption` in its tables, including in their cells, so that it only
%%% works between rows. Therefore, we keep the command `\caption` of the document text and restore it in cells.
\hook_gput_code:nnn
  { begindocument / end }
  { istqb }
  {
    \cs_gset_eq:NN
      \__istqb_caption:w
      \caption
  }
%%% Prepare for typesetting tables, figures, and captions in a cell of another table, such as in the explanations of
%%% answers in sample exams. A figure would be tagged as an aside, which isn't allowed in a table cell, so we tag it as
%%% a section, which may contain a caption, unlike a division.
\cs_new_protected:Nn
  \istqb_table_cell_setup:
  {
    \bool_set_true:N
      \l_istqb_table_in_box_bool
    \cs_set_eq:NN
      \caption
      \__istqb_caption:w
    \AssignStructureRole
      { float / figure }
      { Sect }
  }
%%% End a paragraph cell like the commands `\LT@endpbox` from the package longtable and `\@endpbox` from the package
%%% array, but add 2pt instead of `\@finalstrut\@arstrutbox` and record whether the cell is taller than a single line
%%% of text, see `\istqb_table:nnnnn`.
\cs_new_protected:Nn
  \__istqb_table_end_paragraph_cell:
  {
    \unskip
    \par
    \kern 2pt
    \color@endgroup
    \egroup
    \box_set_to_last:N
      \l_tmpa_box
    \dim_compare:nNnT
      { \box_dp:N \l_tmpa_box } > { \normalbaselineskip }
      {
        \bool_gset_true:N
          \g_istqb_table_multiline_row_bool
      }
    \box_use_drop:N
      \l_tmpa_box
  }
%%% At the end of a row, add a strut to the last cell, unless the row contains several lines of text, see
%%% `\istqb_table:nnnnn`.
\cs_new_protected:Nn
  \__istqb_table_prepare_row_strut:
  {
    \cs_gset_protected:Npn
      \do@row@strut
      {
        \bool_if:NF
          \g_istqb_table_multiline_row_bool
          {
            \hbox_set:Nn
              \l_tmpb_box
              { }
            \box_set_ht:Nn
              \l_tmpb_box
              { \c_istqb_table_row_height_dim }
            \box_set_dp:Nn
              \l_tmpb_box
              { \c_istqb_table_row_depth_dim }
            \box_use_drop:N
              \l_tmpb_box
          }
        \bool_gset_false:N
          \g_istqb_table_multiline_row_bool
        \cs_gset_eq:NN
          \do@row@strut
          \scan_stop:
      }
    \int_compare:nNnT
      { \@multicnt } > { 0 }
      { \do@row@strut }
  }
%%% Typeset a table that may break across pages, repeating the header row on every page. If the boolean
%%% `\l_istqb_table_in_box_bool` is true, typeset a table that can't break across pages instead.
%%%
%%% #1: caption (may be empty), #2: label (may be empty), #3: column specification,
%%% #4: cells of the header row, #5: rows of the table body, each followed by `\\` and a horizontal rule.
\cs_new_protected:Nn
  \istqb_table:nnnnn
  {
    \group_begin:
    \istqb_table_clear_tagging_cell_data:
    \dim_set:Nn
      \tabcolsep
      { 3pt }
    % Reproduce the height of rows in version 1.2.2 of this class, when tables were typeset with the package tabularray
    % with the settings `rows = { ht = \baselineskip }`, `rowsep = 2pt`, and `stretch = 0`:
    %
    % 1. In rows with several lines of text, the first line was preceded by 2pt, which places the first baseline
    %    9.4pt below the top of the row. We make the strut of the package array just as tall. The package array
    %    multiplies the depth of \strutbox (3.6pt) and the sum of its height and \extrarowheight by \arraystretch.
    \cs_set:Npn
      \arraystretch
      { 1.5 }
    \dim_set:Nn
      \extrarowheight
      { \c_istqb_table_first_line_height_dim / 3 * 2 - \box_ht:N \strutbox }
    % 2. In cells with several lines of text, the last line was followed by 2pt instead of the depth of a strut. We
    %    modify the commands `\LT@endpbox` from the package longtable and `\@endpbox` from the package array, which
    %    end paragraph cells.
    \cs_set_protected:Npn
      \LT@endpbox
      {
        \__istqb_table_end_paragraph_cell:
        \the \LT@p@ftn
        \global \LT@p@ftn { }
        \hfil
      }
    \cs_set_protected:Npn
      \@endpbox
      {
        \__istqb_table_end_paragraph_cell:
        \hfil
      }
    % 3. In rows with a single line of text, the text was centered in \baselineskip and surrounded by 2pt, which
    %    places the baseline 10.6pt below the top of the row and 5.4pt above its bottom. At the end of each row, we
    %    add a strut that is just as tall and deep to the last cell, unless the row contains several lines of text.
    %    The package array adds the strut in the macro `\do@row@strut` after the last cell of a row has been typeset,
    %    unless the last cell is a `\multicolumn`, which has already been typeset, so we add the strut directly. We
    %    modify the commands `\LT@t@bularcr` from the package longtable and `\@xarraycr` from the package array, which
    %    end rows.
    \bool_gset_false:N
      \g_istqb_table_multiline_row_bool
    \cs_set_eq:NN
      \__istqb_table_original_LT_t_bularcr:
      \LT@t@bularcr
    \cs_set_protected:Npn
      \LT@t@bularcr
      {
        \__istqb_table_prepare_row_strut:
        \__istqb_table_original_LT_t_bularcr:
      }
    \cs_set_eq:NN
      \__istqb_table_original_xarraycr:
      \@xarraycr
    \cs_set_protected:Npn
      \@xarraycr
      {
        \__istqb_table_prepare_row_strut:
        \__istqb_table_original_xarraycr:
      }
    \tl_if_empty:nTF
      { #1 }
      {
        \skip_set:Nn \LTpre { \medskipamount }
        \skip_set:Nn \LTpost { \medskipamount }
        % Don't increment the counter of tables for tables without captions.
        \cs_set:Npn
          \LTcaptype
          { }
      }
      {
        % In longtable, the caption is in a row as tall as a row with a single line of text (10.6pt above the baseline).
        % In version 1.2.2 of this class, tabularray typeset the caption at its natural height (7.4pt).
        \skip_set:Nn \LTpre { 1.5 \bigskipamount - 3.2pt }
        \skip_set:Nn \LTpost { 1.5 \bigskipamount }
      }
    \bool_if:NTF
      \l_istqb_table_in_box_bool
      {
        % In a box, use the package tabularx if the table contains X columns and the package array otherwise. Like
        % the package longtable, center the table and surround it with \LTpre and \LTpost. Unlike the package
        % longtable, the packages array and tabularx don't know the header row, so we tag it as a header row ourselves.
        \tag_if_active:T
          {
            \tagpdfsetup
              { table / header-rows = { 1 } }
          }
        \tl_if_in:nnTF
          { #3 }
          { X }
          {
            \tl_set:Nn
              \l_istqb_table_tl
              { \begin { tabularx } { \linewidth } { #3 } }
            \tl_set:Nn
              \l_istqb_table_end_tl
              { \end { tabularx } }
          }
          {
            \tl_set:Nn
              \l_istqb_table_tl
              { \begin { tabular } { #3 } }
            \tl_set:Nn
              \l_istqb_table_end_tl
              { \end { tabular } }
          }
        \tl_put_right:Nn
          \l_istqb_table_tl
          {
            \hline
            \rowcolor { istqbgraytableheader }
            #4 \\
            \hline
            #5
          }
        \tl_put_right:NV
          \l_istqb_table_tl
          \l_istqb_table_end_tl
        \par
        \skip_vertical:N
          \LTpre
        \centering
        % Typeset the caption above the table, like a caption in a float of type `table`. Tag the caption and the table
        % as a section, since a caption isn't allowed directly in a table cell.
        \tl_if_empty:nF
          { #1 }
          {
            \tag_struct_begin:n
              { tag = Sect }
            \cs_set:Npn
              \@captype
              { table }
            \skip_zero:N
              \abovecaptionskip
            \caption { #1 }
            \tl_if_empty:nF
              { #2 }
              { \label { #2 } }
            \par
            \skip_vertical:n
              { 6pt }
          }
        \tl_use:N
          \l_istqb_table_tl
        \par
        \tl_if_empty:nF
          { #1 }
          { \tag_struct_end: }
        \skip_vertical:N
          \LTpost
      }
      {
        % Use the package xltabular if the table contains X columns and the package longtable otherwise.
        \tl_if_in:nnTF
          { #3 }
          { X }
          {
            \tl_set:Nn
              \l_istqb_table_tl
              { \begin { xltabular } { \linewidth } { #3 } }
            \tl_set:Nn
              \l_istqb_table_end_tl
              { \end { xltabular } }
          }
          {
            \tl_set:Nn
              \l_istqb_table_tl
              { \begin { longtable } { #3 } }
            \tl_set:Nn
              \l_istqb_table_end_tl
              { \end { longtable } }
          }
        % Typeset the caption and the header row on the first page.
        \tl_if_empty:nF
          { #1 }
          {
            \tl_put_right:Nn
              \l_istqb_table_tl
              { \caption { #1 } }
            \tl_if_empty:nF
              { #2 }
              {
                \tl_put_right:Nn
                  \l_istqb_table_tl
                  { \label { #2 } }
              }
            % Like tabularray in version 1.2.2 of this class, put 6pt rather than \baselineskip below the caption.
            \tl_put_right:Nn
              \l_istqb_table_tl
              {
                \\ [ \dimexpr 6pt - \normalbaselineskip \relax ]
                \hline
                \rowcolor { istqbgraytableheader }
                #4 \\
                \hline
                \endfirsthead
              }
          }
        % Typeset the header row on the following pages (and on the first page if there is no caption).
        \tl_put_right:Nn
          \l_istqb_table_tl
          {
            \hline
            \rowcolor { istqbgraytableheader }
            #4 \\
            \hline
            \endhead
            #5
          }
        \tl_put_right:NV
          \l_istqb_table_tl
          \l_istqb_table_end_tl
        \tl_use:N
          \l_istqb_table_tl
      }
    \group_end:
    \istqb_table_clear_tagging_cell_data:
    % Like tabularray in version 1.2.2 of this class, don't add interline glue between the table and the next line.
    \nointerlineskip
  }
\cs_generate_variant:Nn
  \istqb_table:nnnnn
  { nnnVV }
%%% Typeset a table from rows separated by `\\`, where the first row is the header row.
%%%
%%% #1: caption (may be empty), #2: label (may be empty), #3: column specification, #4: rows.
\cs_new_protected:Nn
  \istqb_table_from_rows:nnnn
  {
    \seq_set_split:Nnn
      \l_istqb_table_rows_seq
      { \\ }
      { #4 }
    \seq_pop_left:NN
      \l_istqb_table_rows_seq
      \l_istqb_table_header_tl
    \tl_clear:N
      \l_istqb_table_body_tl
    \seq_map_inline:Nn
      \l_istqb_table_rows_seq
      {
        \tl_if_blank:nF
          { ##1 }
          {
            \tl_put_right:Nn
              \l_istqb_table_body_tl
              { ##1 \\ \hline }
          }
      }
    \istqb_table:nnnVV
      { #1 }
      { #2 }
      { #3 }
      \l_istqb_table_header_tl
      \l_istqb_table_body_tl
  }
\cs_generate_variant:Nn
  \istqb_table_from_rows:nnnn
  { VVnn }
%%% A table environment with optional keys `caption` and `label` and a mandatory column specification.
\NewDocumentEnvironment
  { istqbtable }
  { O { } m +b }
  {
    \group_begin:
    \keys_set:nn
      { istqb / table }
      { #1 }
    \istqb_table_from_rows:VVnn
      \l_istqb_table_caption_tl
      \l_istqb_table_label_tl
      { #2 }
      { #3 }
    \group_end:
  }
  { }
\ExplSyntaxOff

%% Revision History
\NewDocumentEnvironment{istqbrevisionhistory}{+b}{%
  \begin{istqbtable}{|l|l|X|}#1\end{istqbtable}%
}{}

% Structure Tables
\ExplSyntaxOn
\tl_new:N
  \l_istqb_external_document_basename_tl
\int_new:N
  \l_istqb_external_document_last_page_int
%%% The pages are included as images. Their alternative text says which page of how many it is, e.g. "Page 5 of 12".
\cs_new:Nn
  \istqb_structure_tables_alt:n
  {
    \istqbpagename
    \c_space_tl
    #1
    \c_space_tl
    \istqboutofname
    \c_space_tl
    \int_use:N
      \l_istqb_external_document_last_page_int
  }
\cs_new_protected:Nn
  \istqb_structure_tables:n
  {
    %%% Unlike `\pdfximage`, which only exists in pdfTeX, `\graphics_get_pagecount:nN` works with LuaTeX.
    \graphics_get_pagecount:nN
      { #1.pdf }
      \l_tmpa_tl
    \int_set:Nn
      \l_istqb_external_document_last_page_int
      { \l_tmpa_tl }
    % Overview
    \istqblandscapebegin
    \int_compare:nNnTF
      { \l_istqb_external_document_last_page_int } > { 3 }
      {
        \includegraphics
          [
            page = 4,
            trim = {1.75cm~7.5cm~1.75cm~0.75cm},
            clip,
            alt = { \istqb_structure_tables_alt:n { 4 } },
          ]
          { #1 }
      }
      {
        % For placeholder or incorrect inputs, display at least page 1.
        \centering
        \includegraphics
          [
            page = 1,
            keepaspectratio,
            width = \linewidth,
            height = 0.5\paperheight,
            alt = { \istqb_structure_tables_alt:n { 1 } },
          ]
          { #1 }
      }
    \istqblandscapeend
    % Structure Tables
    \int_step_inline:nnn
      { 5 }
      { \l_istqb_external_document_last_page_int }
      {
        \centering
        \includegraphics
          [
            page = ##1,
            height = 0.7\paperheight,
            trim = {0.75cm~0.75cm~0.75cm~0.75cm},
            clip,
            alt = { \istqb_structure_tables_alt:n { ##1 } },
          ]
          { #1 }
        \par
      }
  }
\newcommand
  \istqbstructuretables
  [ 1 ]
  {
    \file_parse_full_name:nNNN
      { #1 }
      \l_tmpa_tl
      \l_istqb_external_document_basename_tl
      \l_tmpb_tl
    \istqb_structure_tables:V
      \l_istqb_external_document_basename_tl
  }
\cs_generate_variant:Nn
  \istqb_structure_tables:n
  { V }
\ExplSyntaxOff

% Unicode characters
\RequirePackage{newunicodechar}
%% Typeset a substitute for a character that is missing from the font. In tagged PDF, the original character is
%% recorded as the actual text of the substitute, so that it is extracted correctly, e.g. by assistive technologies.
%% See also <https://github.com/istqborg/istqb_product_base/issues/152#issuecomment-5715946481>.
%%
%% The first argument of `\istqbactualtext` is the character code of the original character rather than the character
%% itself, since the character is active and would be expanded when read back from auxiliary files such as `.toc`.
\ExplSyntaxOn
\cs_new_protected:Npn
  \istqbactualtext
  #1#2
  {
    \tag_mc_end_push:
    \exp_args:Ne
      \tag_mc_begin:n
      { actualtext = \char_generate:nn { #1 } { 12 } }
    #2
    \tag_mc_end:
    \tag_mc_begin_pop:n
      { }
  }
\ExplSyntaxOff
\newcommand\istqbnewsubstitutedunicodechar[2]{%
  \newunicodechar{#1}{\texorpdfstring{\istqbactualtext{`#1}{#2}}{#1}}%
}
%% Subscripts
\istqbnewsubstitutedunicodechar{₀}{\textsubscript{0}}
\istqbnewsubstitutedunicodechar{₁}{\textsubscript{1}}
\istqbnewsubstitutedunicodechar{₂}{\textsubscript{2}}
\istqbnewsubstitutedunicodechar{₃}{\textsubscript{3}}
\istqbnewsubstitutedunicodechar{₄}{\textsubscript{4}}
\istqbnewsubstitutedunicodechar{₅}{\textsubscript{5}}
\istqbnewsubstitutedunicodechar{₆}{\textsubscript{6}}
\istqbnewsubstitutedunicodechar{₇}{\textsubscript{7}}
\istqbnewsubstitutedunicodechar{₈}{\textsubscript{8}}
\istqbnewsubstitutedunicodechar{₉}{\textsubscript{9}}
\istqbnewsubstitutedunicodechar{ₐ}{\textsubscript{a}}
\istqbnewsubstitutedunicodechar{ₑ}{\textsubscript{e}}
\istqbnewsubstitutedunicodechar{ₒ}{\textsubscript{o}}
\istqbnewsubstitutedunicodechar{ₓ}{\textsubscript{x}}
\istqbnewsubstitutedunicodechar{ₕ}{\textsubscript{h}}
\istqbnewsubstitutedunicodechar{ₖ}{\textsubscript{k}}
\istqbnewsubstitutedunicodechar{ₗ}{\textsubscript{l}}
\istqbnewsubstitutedunicodechar{ₘ}{\textsubscript{m}}
\istqbnewsubstitutedunicodechar{ₙ}{\textsubscript{n}}
\istqbnewsubstitutedunicodechar{ₚ}{\textsubscript{p}}
\istqbnewsubstitutedunicodechar{ₛ}{\textsubscript{s}}
\istqbnewsubstitutedunicodechar{ₜ}{\textsubscript{t}}
\istqbnewsubstitutedunicodechar{₊}{\textsubscript{+}}
\istqbnewsubstitutedunicodechar{₋}{\textsubscript{-}}
\istqbnewsubstitutedunicodechar{₌}{\textsubscript{=}}
\istqbnewsubstitutedunicodechar{₍}{\textsubscript{(}}
\istqbnewsubstitutedunicodechar{₎}{\textsubscript{)}}
%% Superscripts
\istqbnewsubstitutedunicodechar{⁰}{\textsuperscript{0}}
\istqbnewsubstitutedunicodechar{¹}{\textsuperscript{1}}
\istqbnewsubstitutedunicodechar{²}{\textsuperscript{2}}
\istqbnewsubstitutedunicodechar{³}{\textsuperscript{3}}
\istqbnewsubstitutedunicodechar{⁴}{\textsuperscript{4}}
\istqbnewsubstitutedunicodechar{⁵}{\textsuperscript{5}}
\istqbnewsubstitutedunicodechar{⁶}{\textsuperscript{6}}
\istqbnewsubstitutedunicodechar{⁷}{\textsuperscript{7}}
\istqbnewsubstitutedunicodechar{⁸}{\textsuperscript{8}}
\istqbnewsubstitutedunicodechar{⁹}{\textsuperscript{9}}
\istqbnewsubstitutedunicodechar{ⁱ}{\textsuperscript{i}}
\istqbnewsubstitutedunicodechar{ⁿ}{\textsuperscript{n}}
\istqbnewsubstitutedunicodechar{⁺}{\textsuperscript{+}}
\istqbnewsubstitutedunicodechar{⁻}{\textsuperscript{-}}
\istqbnewsubstitutedunicodechar{⁼}{\textsuperscript{=}}
\istqbnewsubstitutedunicodechar{⁽}{\textsuperscript{(}}
\istqbnewsubstitutedunicodechar{⁾}{\textsuperscript{)}}
%% Punctuation
\newunicodechar{−}{--}  % Render the minus sign as an en-dash, assuming that the author mistyped.
%% Math
\newunicodechar{≤}{\ensuremath{\leq}}
\newunicodechar{≥}{\ensuremath{\geq}}
\newunicodechar{≠}{\ensuremath{\neq}}
%% Spacing
\istqbnewsubstitutedunicodechar{ }{\,}
\istqbnewsubstitutedunicodechar{ }{\,}
\newunicodechar{​}{}
%% Box-drawing characters from old code pages (e.g. CP437)
\RequirePackage{pmboxdraw}
\newunicodechar{─}{\textSFx}
\newunicodechar{━}{\pmboxdrawuni{2501}}
\newunicodechar{│}{\textSFxi}
\newunicodechar{┃}{\pmboxdrawuni{2503}}
\newunicodechar{┌}{\textSFi}
\newunicodechar{┍}{\pmboxdrawuni{250D}}
\newunicodechar{┎}{\pmboxdrawuni{250E}}
\newunicodechar{┏}{\pmboxdrawuni{250F}}
\newunicodechar{┐}{\textSFiii}
\newunicodechar{┑}{\pmboxdrawuni{2511}}
\newunicodechar{┒}{\pmboxdrawuni{2512}}
\newunicodechar{┓}{\pmboxdrawuni{2513}}
\newunicodechar{└}{\textSFii}
\newunicodechar{┕}{\pmboxdrawuni{2515}}
\newunicodechar{┖}{\pmboxdrawuni{2516}}
\newunicodechar{┗}{\pmboxdrawuni{2517}}
\newunicodechar{┘}{\textSFiv}
\newunicodechar{┙}{\pmboxdrawuni{2519}}
\newunicodechar{┚}{\pmboxdrawuni{251A}}
\newunicodechar{┛}{\pmboxdrawuni{251B}}
\newunicodechar{├}{\textSFviii}
\newunicodechar{┝}{\pmboxdrawuni{251D}}
\newunicodechar{┞}{\pmboxdrawuni{251E}}
\newunicodechar{┟}{\pmboxdrawuni{251F}}
\newunicodechar{┠}{\pmboxdrawuni{2520}}
\newunicodechar{┡}{\pmboxdrawuni{2521}}
\newunicodechar{┢}{\pmboxdrawuni{2522}}
\newunicodechar{┣}{\pmboxdrawuni{2523}}
\newunicodechar{┤}{\textSFix}
\newunicodechar{┥}{\pmboxdrawuni{2525}}
\newunicodechar{┦}{\pmboxdrawuni{2526}}
\newunicodechar{┧}{\pmboxdrawuni{2527}}
\newunicodechar{┨}{\pmboxdrawuni{2528}}
\newunicodechar{┩}{\pmboxdrawuni{2529}}
\newunicodechar{┪}{\pmboxdrawuni{252A}}
\newunicodechar{┫}{\pmboxdrawuni{252B}}
\newunicodechar{┬}{\textSFvi}
\newunicodechar{┭}{\pmboxdrawuni{252D}}
\newunicodechar{┮}{\pmboxdrawuni{252E}}
\newunicodechar{┯}{\pmboxdrawuni{252F}}
\newunicodechar{┰}{\pmboxdrawuni{2530}}
\newunicodechar{┱}{\pmboxdrawuni{2531}}
\newunicodechar{┲}{\pmboxdrawuni{2532}}
\newunicodechar{┳}{\pmboxdrawuni{2533}}
\newunicodechar{┴}{\textSFvii}
\newunicodechar{┵}{\pmboxdrawuni{2535}}
\newunicodechar{┶}{\pmboxdrawuni{2536}}
\newunicodechar{┷}{\pmboxdrawuni{2537}}
\newunicodechar{┸}{\pmboxdrawuni{2538}}
\newunicodechar{┹}{\pmboxdrawuni{2539}}
\newunicodechar{┺}{\pmboxdrawuni{253A}}
\newunicodechar{┻}{\pmboxdrawuni{253B}}
\newunicodechar{┼}{\textSFv}
\newunicodechar{┽}{\pmboxdrawuni{253D}}
\newunicodechar{┾}{\pmboxdrawuni{253E}}
\newunicodechar{┿}{\pmboxdrawuni{253F}}
\newunicodechar{╀}{\pmboxdrawuni{2540}}
\newunicodechar{╁}{\pmboxdrawuni{2541}}
\newunicodechar{╂}{\pmboxdrawuni{2542}}
\newunicodechar{╃}{\pmboxdrawuni{2543}}
\newunicodechar{╄}{\pmboxdrawuni{2544}}
\newunicodechar{╅}{\pmboxdrawuni{2545}}
\newunicodechar{╆}{\pmboxdrawuni{2546}}
\newunicodechar{╇}{\pmboxdrawuni{2547}}
\newunicodechar{╈}{\pmboxdrawuni{2548}}
\newunicodechar{╉}{\pmboxdrawuni{2549}}
\newunicodechar{╊}{\pmboxdrawuni{254A}}
\newunicodechar{╋}{\pmboxdrawuni{254B}}
\newunicodechar{═}{\textSFxliii}
\newunicodechar{║}{\textSFxxiv}
\newunicodechar{╒}{\textSFli}
\newunicodechar{╓}{\textSFlii}
\newunicodechar{╔}{\textSFxxxix}
\newunicodechar{╕}{\textSFxxii}
\newunicodechar{╖}{\textSFxxi}
\newunicodechar{╗}{\textSFxxv}
\newunicodechar{╘}{\textSFl}
\newunicodechar{╙}{\textSFxlix}
\newunicodechar{╚}{\textSFxxxviii}
\newunicodechar{╛}{\textSFxxviii}
\newunicodechar{╜}{\textSFxxvii}
\newunicodechar{╝}{\textSFxxvi}
\newunicodechar{╞}{\textSFxxxvi}
\newunicodechar{╟}{\textSFxxxvii}
\newunicodechar{╠}{\textSFxlii}
\newunicodechar{╡}{\textSFxix}
\newunicodechar{╢}{\textSFxx}
\newunicodechar{╣}{\textSFxxiii}
\newunicodechar{╤}{\textSFxlvii}
\newunicodechar{╥}{\textSFxlviii}
\newunicodechar{╦}{\textSFxli}
\newunicodechar{╧}{\textSFxlv}
\newunicodechar{╨}{\textSFxlvi}
\newunicodechar{╩}{\textSFxl}
\newunicodechar{╪}{\textSFliv}
\newunicodechar{╫}{\textSFliii}
\newunicodechar{╬}{\textSFxliv}
\newunicodechar{╴}{\pmboxdrawuni{2574}}
\newunicodechar{╵}{\pmboxdrawuni{2575}}
\newunicodechar{╶}{\pmboxdrawuni{2576}}
\newunicodechar{╷}{\pmboxdrawuni{2577}}
\newunicodechar{╸}{\pmboxdrawuni{2578}}
\newunicodechar{╹}{\pmboxdrawuni{2579}}
\newunicodechar{╺}{\pmboxdrawuni{257A}}
\newunicodechar{╻}{\pmboxdrawuni{257B}}
\newunicodechar{╼}{\pmboxdrawuni{257C}}
\newunicodechar{╽}{\pmboxdrawuni{257D}}
\newunicodechar{╾}{\pmboxdrawuni{257E}}
\newunicodechar{╿}{\pmboxdrawuni{257F}}
\newunicodechar{▀}{\textupblock}
\newunicodechar{▁}{\pmboxdrawuni{2581}}
\newunicodechar{▂}{\pmboxdrawuni{2582}}
\newunicodechar{▃}{\pmboxdrawuni{2583}}
\newunicodechar{▄}{\textdnblock}
\newunicodechar{▅}{\pmboxdrawuni{2585}}
\newunicodechar{▆}{\pmboxdrawuni{2586}}
\newunicodechar{▇}{\pmboxdrawuni{2587}}
\newunicodechar{█}{\textblock}
\newunicodechar{▉}{\pmboxdrawuni{2589}}
\newunicodechar{▊}{\pmboxdrawuni{258A}}
\newunicodechar{▋}{\pmboxdrawuni{258B}}
\newunicodechar{▌}{\textlfblock}
\newunicodechar{▍}{\pmboxdrawuni{258D}}
\newunicodechar{▎}{\pmboxdrawuni{258E}}
\newunicodechar{▏}{\pmboxdrawuni{258F}}
\newunicodechar{▐}{\textrtblock}
\newunicodechar{░}{\textltshade}
\newunicodechar{▒}{\textshade}
\newunicodechar{▓}{\textdkshade}
\newunicodechar{▔}{\pmboxdrawuni{2594}}
\newunicodechar{▕}{\pmboxdrawuni{2595}}
\newunicodechar{▖}{\pmboxdrawuni{2596}}
\newunicodechar{▗}{\pmboxdrawuni{2597}}
\newunicodechar{▘}{\pmboxdrawuni{2598}}
\newunicodechar{▙}{\pmboxdrawuni{2599}}
\newunicodechar{▚}{\pmboxdrawuni{259A}}
\newunicodechar{▛}{\pmboxdrawuni{259B}}
\newunicodechar{▜}{\pmboxdrawuni{259C}}
\newunicodechar{▝}{\pmboxdrawuni{259D}}
\newunicodechar{▞}{\pmboxdrawuni{259E}}
\newunicodechar{▟}{\pmboxdrawuni{259F}}
%% Miscellaneous
\newunicodechar{®}{\textsuperscript{\textregistered}}
\newunicodechar{►}{\makebox[\fontcharwd\font`0][c]{\ensuremath{\blacktriangleright}}}

% Miscellaneous
\RequirePackage{lipsum}  % The `lipsum` package is used in a complex table from the example document.
