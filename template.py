# -*- coding: utf-8 -*-

"""
Processes ISTQB documents written with the LaTeX+Markdown template.

"""

from argparse import ArgumentParser, Namespace
from collections import defaultdict
from configparser import ConfigParser
from contextlib import contextmanager, ExitStack
from itertools import chain, repeat
from functools import lru_cache
import json
import logging
from multiprocessing import Pool
from pathlib import Path
import subprocess
from subprocess import CalledProcessError
from tempfile import NamedTemporaryFile, TemporaryDirectory
from typing import Any, Callable, Dict, Iterable, List, Optional, Set, Tuple, Union, TYPE_CHECKING
import os
import re
import shutil
import signal
import sys

from git import Repo, InvalidGitRepositoryError
import yamale
import yaml


LOGGER = logging.getLogger(__name__)

METADATA_FILETYPES = ['all', 'all-yaml', 'user-yaml'] + sorted([
  'metadata', 'questions-yaml', 'questions-markdown', 'languages', 'traceability-matrix',
])
DOCUMENT_FILETYPES = sorted(['xlsx', 'markdown', 'eps', 'tex', 'bib'])
FILETYPES = METADATA_FILETYPES + DOCUMENT_FILETYPES

VALIDATABLE_FILETYPES = ['all', 'all-yaml'] + sorted([
  'metadata', 'questions-yaml', 'languages', 'traceability-matrix', 'tex', 'markdown',
])
CONVERT_TO_DOCX_FILETYPES = ['all', 'user-yaml'] + sorted(['markdown', 'bib'])

CURRENT_DIRECTORY = Path('.').resolve()
ROOT_DIRECTORY = Path(__file__).parent.resolve()
SCHEMA_DIRECTORY = ROOT_DIRECTORY / 'schema'
ROOT_COPY_DIRECTORY = CURRENT_DIRECTORY / 'istqb_product_base'
EXAMPLE_DOCUMENT = CURRENT_DIRECTORY / 'example-document.tex'

CURRENT_REPOSITORY: Optional[Repo]
try:
    CURRENT_REPOSITORY = Repo(CURRENT_DIRECTORY, search_parent_directories=True)
except InvalidGitRepositoryError:
    CURRENT_REPOSITORY = None

LATEXMKRC = ROOT_DIRECTORY / 'latexmkrc'
# LuaLaTeX with tagging takes several minutes to compile a long document, especially when a CI runner with few cores
# compiles several documents in parallel.
LATEXMK_TIMEOUT = 1800
# The exit status of a compilation that took longer than its timeout, as with the command `timeout` of GNU coreutils.
TIMEOUT_EXIT_STATUS = 124
# Deriving HTML from a PDF file and converting it with pandoc take seconds even for documents with hundreds of pages.
HTML_TIMEOUT = 600
PDFTOOLKIT_DIRECTORY = ROOT_DIRECTORY / 'pdftoolkit'
PDFTOOLKIT_DRIVER = PDFTOOLKIT_DIRECTORY / 'pdf-to-html.php'
PANDOC_DIRECTORY = ROOT_DIRECTORY / 'pandoc'
PANDOC_HTML_READER = PANDOC_DIRECTORY / 'istqb-html.lua'
PANDOC_CSS = PANDOC_DIRECTORY / 'istqb.css'
PANDOC_HTML_CSS = PANDOC_DIRECTORY / 'html.css'
PANDOC_HTML_FILTER = PANDOC_DIRECTORY / 'html.lua'

PANDOC_INPUT_FORMAT = 'commonmark'
PANDOC_EXTENSIONS = ['bracketed_spans', 'fancy_lists', 'pipe_tables', 'raw_attribute']

BUILTIN_IDENTIFIERS = {'section:references', 'section:further-reading'}

ISTQB_APPENDICES_REGEXP = re.compile(r'\\begin{istqbappendices}.*', re.DOTALL)
MARKDOWNINPUT_REGEXP = re.compile(r'\\markdownInput(\[.*?\])?{(?P<filename>.*?)}', re.DOTALL)
ADDBIBRESOURCE_REGEXP = re.compile(r'\\addbibresource{(?P<filename>.*?)}', re.DOTALL)

ATTRIBUTES_REGEXPS = {
    'section': re.compile(
        '|'.join([
            r'^\s*#.*\{([^}]*)\}\s*$',  # ATX headers
            r'^\s*(?!\s|#).*\{([^}]*)\}\s*\n\s*[=-]',  # Setext headers
        ]),
        re.MULTILINE
    ),
    'figure': re.compile(r'!\[([^]]+)'),  # Figures
    'table': re.compile(r'^\s{1,3}:.*\{([^}]*)\}\s*$', re.MULTILINE),  # Pipe tables
}
CROSS_REFERENCE_REGEXP = re.compile(
    '|'.join([
        r'<#(.+?)>',  # Relative autolink
        r']\(#(.+?)\)',  # Relative direct link
    ])
)
BIBLIOGRAPHIC_REFERENCE_REGEXP = re.compile(r'(?<![a-zA-Z0-9])@([-a-zA-Z0-9#$%&+<>~/_:.?]+)')  # Bracketed and text citations
BIBENTRY_REGEXP = re.compile(r'^\s*@[^{]+\{(.+?)\s*,\s*$', re.MULTILINE)
IDENTIFIER_REGEXP = re.compile(r'#(?P<identifier>\S+)')
MARKDOWN_IMAGE_REGEXP = re.compile(  # Inline images such as `![label](source "caption"){width=3cm alt="..."}`
    r'!\[[^\]]*\]'
    r'\(\s*(?P<source>[^\s)]*)(?:\s+(?:"[^"]*"|\'[^\']*\'))?\s*\)'
    r'(?:\{(?P<attributes>[^}]*)\})?'
)
ALT_ATTRIBUTE_REGEXP = re.compile(r'(?<![-\w])alt\s*=\s*(?:"(?P<double>[^"]*)"|\'(?P<single>[^\']*)\'|(?P<bare>[^\s"\']+))')

XLSX_REGEXP = re.compile(r'\.xlsx$', flags=re.IGNORECASE)
EPS_REGEXP = re.compile(r'\.eps$', flags=re.IGNORECASE)
TEX_REGEXP = re.compile(r'(?<!\.md)\.tex$', flags=re.IGNORECASE)
BIB_REGEXP = re.compile(r'\.bib$', flags=re.IGNORECASE)
MARKDOWN_REGEXP = re.compile(r'\.(md|mdown|markdown)$', flags=re.IGNORECASE)
YAML_REGEXP = re.compile(r'\.ya?ml$', flags=re.IGNORECASE)
TEMPLATE_REGEXP = re.compile(r'\.(sty|cls|lua)$', flags=re.IGNORECASE)

METADATA_REGEXP = re.compile(r'metadata.*%s' % YAML_REGEXP.pattern, flags=re.IGNORECASE)
QUESTIONS_YAML_REGEXP = re.compile(r'questions.*%s' % YAML_REGEXP.pattern, flags=re.IGNORECASE)
QUESTIONS_MARKDOWN_REGEXP = re.compile(r'.*question.*%s' % MARKDOWN_REGEXP.pattern, flags=re.IGNORECASE)
BOILERPLATE_MARKDOWN_REGEXP = re.compile(r'.*(copyright|revisions).*%s' % MARKDOWN_REGEXP.pattern, flags=re.IGNORECASE)
LANGUAGES_REGEXP = re.compile(r'..%s' % YAML_REGEXP.pattern, flags=re.IGNORECASE)
TRACEABILITY_MATRIX_REGEXP = re.compile(r'traceability-matrix%s' % YAML_REGEXP.pattern, flags=re.IGNORECASE)

QUESTIONS_METADATA_REGEXP = re.compile(r'\s{0,3}#\s*metadata\s*', flags=re.IGNORECASE)
QUESTIONS_QUESTION_REGEXP = re.compile(r'\s{0,3}##\s*question\s*', flags=re.IGNORECASE)
QUESTIONS_ANSWERS_REGEXP = re.compile(r'\s{0,3}##\s*answers\s*', flags=re.IGNORECASE)
QUESTIONS_ANSWER_REGEXP = re.compile(
    r'^[ ]{0,3}(?P<number_or_letter>[a-e1-5])[.)]((?!\n\n)\s)*(?P<text>((?!(\r?\n|\r){2})(?!^\s{0,3}[a-e1-5][.)]).)*)',
    flags=re.MULTILINE | re.DOTALL,
)
QUESTIONS_EXPLANATION_REGEXP = re.compile(r'\s{0,3}##\s*(explanation|justification)\s*', flags=re.IGNORECASE)

VARIABLE_PREFIX, VARIABLE_SUFFIX = r'(?:^|(?<=[^\\]))(?P<backslashes>(?:\\\\)*)', r'\$\{(?P<variable_name>[^}]+)\}'
VARIABLE_REGEXP = re.compile(f'{VARIABLE_PREFIX}{VARIABLE_SUFFIX}')
ESCAPED_VARIABLE_REGEXP = re.compile(f'{VARIABLE_PREFIX}\\\\{VARIABLE_SUFFIX}')

PDFTEX_UNPRINTED_REFERENCES = (
    r'pdfTeX warning \(dest\): name\{cite\.[0-9]+@(?P<cite_key>[^}]*)\} has been referenced but does not exist, replaced by a fixed one'
)
PDFTEX_UNPRINTED_REFERENCES = re.compile(PDFTEX_UNPRINTED_REFERENCES.replace(' ', r'\s+'))
MARKDOWN_HEADING_REGEXP = re.compile(r'^(?P<hashes>#{1,6})\s+(?P<title>.*?)(?P<attrs>\s+\{[^{}]*\})?\s*$')
MARKDOWN_LIST_ITEM_REGEXP = re.compile(r'^(?P<indent>\s*)(?:[-*+]|\d+[.)])\s+(?P<text>.+?)\s*$')

TEXLOGFILTER_FORBIDDEN_LINES = re.compile(r'imakeidx|fancyhdr|newunicodechar|hyperref|lipsum|LaTeX Font Warning|\(Font\)|\\@parboxrestore')

TEX_COMMENT_REGEXP = re.compile(r'(?<!\\)(?P<backslashes>(?:\\\\)*)%.*$', re.MULTILINE)
DOCUMENT_METADATA_REGEXP = re.compile(r'\\DocumentMetadata(?![a-zA-Z@])')
BCP_47_LANGUAGE_TAG_REGEXP = re.compile(r'[a-zA-Z]{2,3}(-[a-zA-Z0-9]{1,8})*')


FileLocation = Tuple[Path, int]


@contextmanager
def _replace_variables_for_single_tex_file(input_paths: Iterable[Path], tex_input_path: Path, dry_run=False):
    input_paths = list(input_paths)
    backups = {}
    try:
        for input_path in input_paths:
            # Extract the original content.
            with input_path.open('rb') as f:
                original_content = f.read()
            if not dry_run:
                backups[input_path] = original_content
            text = original_content.decode()
            # Extract all available variables.
            variables: Dict[str, Tuple[Path, str]] = dict()
            metadata_paths = _find_files(file_types=['metadata'], tex_input_paths=[tex_input_path])
            for metadata_path in metadata_paths:
                with metadata_path.open('rt') as f:
                    metadata_text = f.read()
                metadata = yaml.safe_load(metadata_text)
                sources = {
                    'metadata': metadata,
                    'metadata.variables': metadata.get('variables', dict()),
                }
                for source_prefix, source_dict in sources.items():
                    for key, value in source_dict.items():
                        if isinstance(key, str) and isinstance(value, str):
                            key = f'{source_prefix}.{key}'
                            if key in variables:
                                previous_metadata_path, _ = variables[key]
                                raise ValueError(
                                    f'The variable "{key}" has been defined twice for file "{input_path}": '
                                    f'Once in file "{previous_metadata_path}" and once in file "{metadata_path}"'
                                )
                            else:
                                variables[key] = (metadata_path, value)

            # Replace variables in the original content.
            variable_replacements: Dict[str, Tuple[Path, str]] = dict()

            def replace_variable(match):
                variable_name = match.group('variable_name')
                if variable_name not in variables:
                    character_number = match.start('variable_name')
                    line_number = _get_line_number_from_file_location((input_path, character_number))
                    message = f'Variable "${{{variable_name}}}" referenced on line {line_number} of file "{input_path}" not found'
                    if variables:
                        nearest_variable_name = _get_nearest_text(variable_name, variables.keys())
                        metadata_path, _ = variables[nearest_variable_name]
                        message = f'{message}; did you mean "${{{nearest_variable_name}}}" defined in file "{metadata_path}"?'
                    raise ValueError(message)
                else:
                    metadata_path, variable_value = variables[variable_name]
                    variable_replacements[variable_name] = (metadata_path, variable_value)
                    backslashes = '\\' * (len(match.group('backslashes')) // 2)  # halve the number of immediately preceding backslashes
                return f'{backslashes}{variable_value}'

            def unescape_nonvariable(match):
                variable_name = match.group('variable_name')
                backslashes = '\\' * (len(match.group('backslashes')) // 2)  # halve the number of immediately preceding backslashes
                return f'{backslashes}${{{variable_name}}}'

            replaced_text = VARIABLE_REGEXP.sub(replace_variable, text)  # replace unescaped variables with variable values
            replaced_text = ESCAPED_VARIABLE_REGEXP.sub(unescape_nonvariable, replaced_text)  # unescape escaped variables
            if not dry_run:
                with input_path.open('wt') as f:
                    print(replaced_text, file=f)

        yield variable_replacements
    finally:
        # Restore the original content.
        if not dry_run:
            for input_path, original_content in backups.items():
                with input_path.open('wb') as f:
                    f.write(original_content)


@contextmanager
def _replace_variables_for_many_tex_files(tex_input_paths: Iterable[Path], dry_run=False):
    tex_input_paths = list(tex_input_paths)
    seen_input_paths = defaultdict(lambda: list())
    input_paths = dict()
    for tex_input_path in tex_input_paths:
        input_paths[tex_input_path] = list(_find_files(file_types=['markdown'], tex_input_paths=[tex_input_path]))
        for input_path in input_paths[tex_input_path]:
            # Detect ambiguous replacements of unescaped variables.
            with _replace_variables_for_single_tex_file([input_path], tex_input_path, dry_run=True) as variable_replacements:
                variable_replacements_tuple = tuple(sorted(variable_replacements.items()))
                simple_variable_replacements_tuple = tuple(sorted(
                    (key, value)
                    for key, (_, value)
                    in variable_replacements.items()
                ))
                seen_input_paths[input_path].append((tex_input_path, variable_replacements_tuple, simple_variable_replacements_tuple))
            if len(seen_input_paths[input_path]) > 1:
                previous_tex_input_path, previous_variable_replacements_tuple, previous_simple_variable_replacements_tuple = \
                    seen_input_paths[input_path][-2]
                if previous_simple_variable_replacements_tuple != simple_variable_replacements_tuple:
                    previous_variable_replacements_dict = dict(previous_variable_replacements_tuple)
                    previous_simple_variable_replacements_dict = dict(previous_simple_variable_replacements_tuple)
                    variable_replacements_dict = dict(variable_replacements_tuple)
                    simple_variable_replacements_dict = dict(simple_variable_replacements_tuple)
                    for ambiguous_variable in sorted(previous_simple_variable_replacements_dict | simple_variable_replacements_dict):
                        previous_metadata_path, previous_value = previous_variable_replacements_dict[ambiguous_variable]
                        metadata_path, value = variable_replacements_dict[ambiguous_variable]
                        if previous_value != value:
                            break
                    raise ValueError(
                        f'File "{input_path}" uses ambiguous variable "${{{ambiguous_variable}}}" and has been referenced in '
                        f'file "{previous_tex_input_path}", where the variable has value "{previous_value}" defined in file '
                        f'"{previous_metadata_path}", and in file "{tex_input_path}", where the variable has value "{value}" '
                        f'defined in file "{metadata_path}"'
                    )
    with ExitStack() as stack:
        if not dry_run:
            seen_input_paths: Set[Path] = set()
            for tex_input_path in tex_input_paths:
                for input_path in input_paths[tex_input_path]:
                    if input_path in seen_input_paths:
                        continue
                    seen_input_paths.add(input_path)

                    # Perform the variable replacement
                    context_manager = _replace_variables_for_single_tex_file([input_path], tex_input_path, dry_run=False)
                    stack.enter_context(context_manager)
        yield


def _validate_variables_for_single_tex_file(input_paths: Iterable[Path], tex_input_path: Path) -> None:
    with _replace_variables_for_single_tex_file(input_paths, tex_input_path, dry_run=True) as _:
        pass


def _validate_variables_for_many_tex_files(tex_input_paths: Iterable[Path]) -> None:
    with _replace_variables_for_many_tex_files(tex_input_paths, dry_run=True) as _:
        pass


def _get_nearest_text(text: str, texts: Iterable[str]) -> str:
    from rapidfuzz import process, utils
    nearest_text, *_ = process.extractOne(text, texts, processor=utils.default_process)
    return nearest_text


@lru_cache(maxsize=None)  # only show every warning once
def _warning(*args, **kwargs) -> None:
    LOGGER.warning(*args, **kwargs)


@lru_cache(maxsize=None)
def _get_identifiers_from_markdown_file(md_input_path: Path) -> List[Tuple[FileLocation, str]]:
    results = []
    with md_input_path.open('rt') as f:
        text = f.read()
        for prefix, pattern in ATTRIBUTES_REGEXPS.items():
            for attributes_match in pattern.finditer(text):
                group_number, = [group_number + 1 for group_number, group in enumerate(attributes_match.groups()) if group is not None]
                attributes = attributes_match.group(group_number)
                attributes_character_number = attributes_match.start(group_number)

                raw_identifiers = []
                if prefix == 'figure':
                    raw_identifiers.append((attributes, 0))
                else:
                    for identifier_match in IDENTIFIER_REGEXP.finditer(attributes):
                        raw_identifier = identifier_match.group('identifier')
                        assert raw_identifier is not None
                        identifier_character_number = identifier_match.start('identifier')
                        raw_identifiers.append((raw_identifier, identifier_character_number))

                for (raw_identifier, identifier_character_number) in raw_identifiers:
                    identifier = f'{prefix}:{raw_identifier}'
                    character_number = attributes_character_number + identifier_character_number
                    result = (md_input_path, character_number), identifier
                    results.append(result)
    return results


@lru_cache(maxsize=None)
def _get_images_without_alt_texts_from_markdown_file(md_input_path: Path) -> List[Tuple[FileLocation, str]]:
    results = []
    with md_input_path.open('rt') as f:
        text = f.read()
    for image_match in MARKDOWN_IMAGE_REGEXP.finditer(text):
        alt_match = ALT_ATTRIBUTE_REGEXP.search(image_match.group('attributes') or '')
        alt_texts = [] if alt_match is None else [group for group in alt_match.group('double', 'single', 'bare') if group is not None]
        if not alt_texts or not alt_texts[0].strip():
            result = (md_input_path, image_match.start()), image_match.group('source')
            results.append(result)
    return results


def _get_identifiers_from_markdown_files(md_input_paths: Iterable[Path]) -> Iterable[Tuple[FileLocation, str]]:
    for md_input_path in md_input_paths:
        yield from _get_identifiers_from_markdown_file(md_input_path)


@lru_cache(maxsize=None)
def _get_identifiers_from_bib_file(bib_input_path: Path) -> List[Tuple[FileLocation, str]]:
    results = []
    with bib_input_path.open('rt') as f:
        text = f.read()
        for identifier_match in BIBENTRY_REGEXP.finditer(text):
            group_number, = [group_number + 1 for group_number, group in enumerate(identifier_match.groups()) if group is not None]
            identifier = identifier_match.group(group_number)
            character_number = identifier_match.start(group_number)
            result = (bib_input_path, character_number), identifier
            results.append(result)
    return results


def _get_identifiers_from_bib_files(bib_input_paths: Iterable[Path]) -> Iterable[Tuple[FileLocation, str]]:
    for bib_input_path in bib_input_paths:
        yield from _get_identifiers_from_bib_file(bib_input_path)


@lru_cache(maxsize=None)
def _get_cross_references_from_markdown_file(md_input_path: Path) -> List[Tuple[FileLocation, str]]:
    results = []
    with md_input_path.open('rt') as f:
        text = f.read()
        for identifier_match in CROSS_REFERENCE_REGEXP.finditer(text):
            group_number, = [group_number + 1 for group_number, group in enumerate(identifier_match.groups()) if group is not None]
            identifier = identifier_match.group(group_number)
            character_number = identifier_match.start(group_number)
            result = (md_input_path, character_number), identifier
            results.append(result)
    return results


def _get_cross_references_from_markdown_files(md_input_paths: Iterable[Path]) -> Iterable[Tuple[FileLocation, str]]:
    for md_input_path in md_input_paths:
        yield from _get_cross_references_from_markdown_file(md_input_path)


@lru_cache(maxsize=None)
def _get_bibliographic_references_from_markdown_file(md_input_path: Path) -> List[Tuple[FileLocation, str]]:
    results = []
    with md_input_path.open('rt') as f:
        text = f.read()
        for identifier_match in BIBLIOGRAPHIC_REFERENCE_REGEXP.finditer(text):
            group_number, = [group_number + 1 for group_number, group in enumerate(identifier_match.groups()) if group is not None]
            identifier = identifier_match.group(group_number).rstrip(':.?')
            character_number = identifier_match.start(group_number)
            result = (md_input_path, character_number), identifier
            results.append(result)
    return results


def _get_bibliographic_references_from_markdown_files(md_input_paths: Iterable[Path]) -> Iterable[Tuple[FileLocation, str]]:
    for md_input_path in md_input_paths:
        yield from _get_bibliographic_references_from_markdown_file(md_input_path)


def _get_line_number_from_file_location(location: FileLocation) -> int:
    path, character_number = location
    current_character_number = 0
    with path.open('rt') as f:
        for line_number, line in enumerate(f):
            if current_character_number + len(line) >= character_number:
                return line_number + 1
            current_character_number += len(line)
    raise ValueError(
        f'Tried to determine the line number of character {character_number} in file "{path}" '
        f'but found only {current_character_number} characters'
    )


@lru_cache(maxsize=None)
def _get_references_from_tex_file(tex_input_path: Path, include_sources: bool = True,
                                  include_appendices: bool = True) -> List[Tuple[FileLocation, Path, Iterable[Path]]]:
    results = []
    with tex_input_path.open('rt') as f:
        text = f.read()
        if not include_appendices:
            text = ISTQB_APPENDICES_REGEXP.sub('', text)
        for pattern in [MARKDOWNINPUT_REGEXP, ADDBIBRESOURCE_REGEXP]:
            for match in pattern.finditer(text):
                # Yield directly referenced paths.
                original_referenced_path = Path(match.group('filename'))
                character_number = match.start('filename')
                referenced_path = original_referenced_path
                if not referenced_path.is_absolute():
                    referenced_path = tex_input_path.parent / referenced_path
                referenced_path = referenced_path.resolve()
                referenced_paths = [referenced_path]
                # For YAML questions, yield also MD question source files.
                if include_sources and QUESTIONS_YAML_REGEXP.fullmatch(referenced_path.name):
                    for referenced_md_path in sorted(referenced_path.parent.iterdir()):
                        if not referenced_md_path.is_file():
                            continue
                        if QUESTIONS_MARKDOWN_REGEXP.fullmatch(referenced_md_path.name):
                            referenced_md_path = referenced_md_path.resolve()
                            referenced_paths.append(referenced_md_path)
                result = (tex_input_path, character_number), original_referenced_path, referenced_paths
                results.append(result)
    return results


def _get_references_from_tex_files(tex_input_paths: Iterable[Path], *args, **kwargs) -> Iterable[Tuple[FileLocation, Path, Iterable[Path]]]:
    for tex_input_path in tex_input_paths:
        yield from _get_references_from_tex_file(tex_input_path, *args, **kwargs)


def _flatten_references(references: Iterable[Tuple[FileLocation, Path, Iterable[Path]]]) -> Iterable[Path]:
    return chain(*[paths for *_, paths in references])


def _get_flat_references_from_tex_file(tex_input_path: Path, *args, **kwargs) -> Iterable[Path]:
    return _flatten_references(_get_references_from_tex_file(tex_input_path, *args, **kwargs))


def _get_flat_references_from_tex_files(tex_input_paths: Iterable[Path], *args, **kwargs) -> Iterable[Path]:
    return _flatten_references(_get_references_from_tex_files(tex_input_paths, *args, **kwargs))


def _find_files(file_types: Iterable[str], tex_input_paths: Optional[Iterable[Path]] = None, root: Path = Path('.')) -> Iterable[Path]:
    file_types = list(file_types)
    referenced_files = set(_get_flat_references_from_tex_files(tex_input_paths)) if tex_input_paths is not None else None
    seen_paths = set()
    for parent_directory, subdirectories, filenames in os.walk(root, topdown=True, onerror=print, followlinks=True):

        def keep_path(file_type: str, path: Path) -> bool:
            if path.name.startswith('.'):
                return False
            if path.name in {'template.py', 'check-yaml.lua', 'latexmkrc', 'requirements.txt'}:
                return False
            if path.name.startswith('markdowntheme'):
                return False
            if TEMPLATE_REGEXP.search(path.name):
                return False

            if file_type == 'all':
                return True
            if file_type in ('all-yaml', 'user-yaml', 'metadata', 'questions-yaml', 'languages', 'traceability-matrix'):
                all_yaml_match = YAML_REGEXP.search(path.name)

                if not all_yaml_match:
                    return False
                if file_type == 'all-yaml':
                    return True

                metadata_match = METADATA_REGEXP.fullmatch(path.name)
                questions_match = QUESTIONS_YAML_REGEXP.fullmatch(path.name)
                languages_match = path.parent.name == 'languages' and LANGUAGES_REGEXP.fullmatch(path.name)
                traceability_matrix_match = TRACEABILITY_MATRIX_REGEXP.search(path.name)

                if file_type == 'metadata':
                    return bool(metadata_match)
                elif file_type == 'questions-yaml':
                    return bool(questions_match)
                elif file_type == 'languages':
                    return bool(languages_match)
                elif file_type == 'traceability-matrix':
                    return bool(traceability_matrix_match)
                elif file_type == 'user-yaml':
                    return bool(not languages_match)
                else:
                    raise ValueError(f'Unknown file type: {file_type}')
            elif file_type == 'xlsx':
                return bool(XLSX_REGEXP.search(path.name))
            elif file_type == 'eps':
                return bool(EPS_REGEXP.search(path.name))
            elif file_type == 'tex':
                return bool(TEX_REGEXP.search(path.name))
            elif file_type == 'bib':
                return bool(BIB_REGEXP.search(path.name))
            elif file_type == 'markdown':
                return bool(MARKDOWN_REGEXP.search(path.name))
            elif file_type == 'questions-markdown':
                return bool(QUESTIONS_MARKDOWN_REGEXP.fullmatch(path.name))
            else:
                raise ValueError(f'Unknown file type: {file_type}')

        def keep_filename(filename: str) -> Tuple[bool, Optional[Path]]:
            path = (Path(parent_directory) / filename).resolve()
            if referenced_files is not None and path not in referenced_files:
                return False, None
            if not any(keep_path(file_type, path) for file_type in file_types):
                return False, None
            return True, path

        def keep_subdirectory(subdirectory: str) -> bool:
            if subdirectory.startswith('.'):
                return False
            if subdirectory == 'istqb_product_base' and 'languages' not in file_types:
                return False
            if subdirectory in {'template', 'schema', 'markdown', 'venv', 'vendor'}:  # `vendor`: PHP packages of PDFToolkit
                return False
            return True

        removed_subdirectory_indexes = [
            index
            for index, subdirectory in enumerate(subdirectories)
            if not keep_subdirectory(subdirectory)
        ]
        for index in sorted(removed_subdirectory_indexes, reverse=True):
            del subdirectories[index]

        for filename in filenames:
            should_keep, path = keep_filename(filename)
            if should_keep and path not in seen_paths:
                seen_paths.add(path)
                yield path


def _fixup_languages() -> None:
    for path in _find_files(file_types=['languages']):
        _fixup_language(path)


def _run_command(*args: str, text=False, timeout=60) -> Union[str, bytes]:
    # With a timeout, the command runs in a session of its own, so that the timeout also stops the processes that the
    # command started, e.g. LuaLaTeX started by latexmk. Without a timeout, e.g. in the continuous mode of latexmk, the
    # command stays in our session, so that Ctrl+C stops it.
    with subprocess.Popen(
        args, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, start_new_session=timeout is not None,
    ) as process:
        try:
            result, _ = process.communicate(timeout=timeout)
        except subprocess.TimeoutExpired as e:
            if hasattr(os, 'killpg'):
                os.killpg(process.pid, signal.SIGKILL)
            else:
                process.kill()
            # Keep the output of the command until it was stopped.
            e.output, _ = process.communicate()
            raise
    if process.returncode != 0:
        raise CalledProcessError(process.returncode, args, output=result)
    if text:
        result = result.decode(errors='ignore')
    return result


def _find_files_in_tex_live(pathname) -> List[Path]:
    paths = _run_command('kpsewhich', pathname, text=True).splitlines()
    paths = list(map(Path, paths))
    return paths


def _find_file_in_tex_live(pathname) -> Path:
    paths = _find_files_in_tex_live(pathname)
    if len(paths) > 1:
        raise ValueError(f'Multiple files "{pathname}" was found in your TeX installation but only one was expected')
    if len(paths) != 1:
        raise ValueError(f'File "{pathname}" not found in your TeX installation (is TeX installed?)')
    path, = paths
    return path


def _fixup_language(path: Path) -> None:
    # Is `babel-language` already in the language definitions?
    with path.open('rt') as rf:
        input_yaml_text = rf.read()
    input_yaml = yaml.safe_load(input_yaml_text)
    if 'babel-language' in input_yaml:
        LOGGER.debug('File "%s" already contains `babel-language`', path)
        return

    # Determine the babel name of the language.
    iso_code = path.name[:2]
    pathname = f'{iso_code}/babel-{iso_code}.ini'
    config_filename = _find_file_in_tex_live(pathname)

    config = ConfigParser()
    config.read(config_filename)
    if 'identification' not in config:
        raise ValueError(f'Section "identification" not found in file "{config_filename}"')
    if 'name.babel' not in config['identification']:
        raise ValueError(f'Field "name.babel" not found in section "identification" of file "{config_filename}"')
    babel_names = config['identification']['name.babel'].split()
    assert len(babel_names) > 0
    babel_name, *_ = babel_names
    if len(babel_names) > 1:
        LOGGER.info(
            'Found multiple babel names in file "%s": %s; using the first one: "%s"',
            config_filename, ', '.join(f'"{name}"' for name in babel_names), babel_name,
        )

    # Add `babel-language` on top of the language definitions.
    LOGGER.info('Added "babel-language: %s" to file "%s"', babel_name, path)
    with path.open('wt') as wf:
        print(f'babel-language: {json.dumps(babel_name, ensure_ascii=False)}', file=wf)
        wf.write(input_yaml_text)


def _fixup_line_endings() -> None:
    for path in _find_files(file_types=['all-yaml', 'markdown', 'tex', 'bib']):
        with path.open('rt', newline='') as rf:
            input_text = rf.read()
        if '\r' not in input_text:
            return

        LOGGER.info('Translating line endings in file "%s"', path)
        with path.open('rt') as rf:
            input_lines = rf.readlines()
        with path.open('wt', newline='\n') as wf:
            wf.writelines(input_lines)

        with path.open('rt', newline='') as rf:
            input_text = rf.read()
        assert '\r' not in input_text


def _validate_files(file_types: Iterable[str], silent: bool = False) -> None:

    def validate_yaml_file(schema, path: Path):
        data = yamale.make_data(path)
        yamale.validate(schema, data)
        _run_command('texlua', f'{ROOT_DIRECTORY / "check-yaml.lua"}')
        if not silent:
            LOGGER.info('Validated file "%s" with schema "%s"', path, schema.name)

    def validate_tex_file(path: Path):
        document_metadata_line_number = _find_document_metadata(path)
        if document_metadata_line_number is not None:
            raise ValueError(
                f'File "{path}" specifies \\DocumentMetadata on line {document_metadata_line_number}; remove it, since '
                '\\DocumentMetadata is added automatically when the file is compiled to PDF'
            )

        references = list(_get_references_from_tex_files([path]))
        for (tex_input_path, character_number), original_referenced_path, referenced_paths in references:
            line_number = _get_line_number_from_file_location((tex_input_path, character_number))
            if not any(path.exists() for path in referenced_paths):
                message = f'File "{original_referenced_path}" referenced on line {line_number} of file "{tex_input_path}" not found'
                all_filenames = [str(path) for path in _find_files(['all'])]
                if all_filenames:
                    nearest_filename = _get_nearest_text(str(original_referenced_path), all_filenames)
                    nearest_path = Path(nearest_filename)
                    try:
                        nearest_path = nearest_path.relative_to(tex_input_path.parent)
                    except ValueError:
                        pass
                    message = f'{message}; did you mean "{nearest_path}"?'
                raise ValueError(message)

        if not silent:
            LOGGER.info('Validated file "%s" that references %d other files', path, len(references))

    def validate_markdown_file(path: Path, tex_input_path: Path):
        # Check cross-references.
        md_identifiers: Dict[str, List[Tuple[Path, int]]] = defaultdict(lambda: list())
        bib_identifiers: Dict[str, List[Tuple[Path, int]]] = defaultdict(lambda: list())
        cross_references: Dict[str, List[Tuple[Path, int]]] = defaultdict(lambda: list())
        bibliographic_references: Dict[str, List[Tuple[Path, int]]] = defaultdict(lambda: list())
        num_cross_references, num_bibliographic_references = 0, 0

        md_input_paths = list(_find_files(file_types=['markdown'], tex_input_paths=[tex_input_path]))
        for location, md_identifier in _get_identifiers_from_markdown_files(md_input_paths):
            md_identifiers[md_identifier].append(location)
            if len(md_identifiers[md_identifier]) > 1:
                (first_md_input_path, first_character_number), \
                    (second_md_input_path, second_character_number) = md_identifiers[md_identifier]
                first_line_number = _get_line_number_from_file_location((first_md_input_path, first_character_number))
                second_line_number = _get_line_number_from_file_location((second_md_input_path, second_character_number))
                message = (
                    f'Markdown identifier "{md_identifier}" is defined twice, once on line {first_line_number} of file '
                    f'"{first_md_input_path}" and once on line {second_line_number}'
                )
                if first_md_input_path == second_md_input_path:
                    message = f'{message} of the same file'
                else:
                    message = f'{message} of file "{second_md_input_path}"'
                raise ValueError(message)
        bib_input_paths = list(_find_files(file_types=['bib'], tex_input_paths=[tex_input_path]))
        for location, bib_identifier in _get_identifiers_from_bib_files(bib_input_paths):
            bib_identifiers[bib_identifier].append(location)
            if len(bib_identifiers[bib_identifier]) > 1:
                (first_bib_input_path, first_character_number), \
                    (second_bib_input_path, second_character_number) = bib_identifiers[bib_identifier]
                first_line_number = _get_line_number_from_file_location((first_bib_input_path, first_character_number))
                second_line_number = _get_line_number_from_file_location((second_bib_input_path, second_character_number))
                message = (
                    f'BIB identifier "{bib_identifier}" is defined twice, once on line {first_line_number} of file '
                    f'"{first_bib_input_path}" and once on line {second_line_number}'
                )
                if first_bib_input_path == second_bib_input_path:
                    message = f'{message} of the same file'
                else:
                    message = f'{message} of file "{second_bib_input_path}"'
                raise ValueError(message)

        for location, md_identifier in _get_cross_references_from_markdown_files([path]):
            cross_references[md_identifier].append(location)
            num_cross_references += 1
        for location, bib_identifier in _get_bibliographic_references_from_markdown_files([path]):
            bibliographic_references[bib_identifier].append(location)
            num_bibliographic_references += 1

        missing_md_identifiers = cross_references.keys() - md_identifiers.keys() - BUILTIN_IDENTIFIERS
        for missing_md_identifier in missing_md_identifiers:
            (md_input_path, character_number), *_ = cross_references[missing_md_identifier]
            line_number = _get_line_number_from_file_location((md_input_path, character_number))
            message = f'Markdown identifier "{missing_md_identifier}" referenced on line {line_number} of file "{md_input_path}" not found'
            if len(md_input_paths) == 1:
                message = f'{message} in file "{md_input_paths[0]}"'
            else:
                message = f'{message} in any of the {len(md_input_paths)} markdown files referenced from file "{tex_input_path}"'
            if md_identifiers:
                nearest_md_identifier = _get_nearest_text(missing_md_identifier, md_identifiers.keys())
                (md_input_path, character_number), *_ = md_identifiers[nearest_md_identifier]
                line_number = _get_line_number_from_file_location((md_input_path, character_number))
                message = f'{message}; did you mean "{nearest_md_identifier}" defined on line {line_number} of'
                if len(md_input_paths) == 1:
                    message = f'{message} the same file?'
                else:
                    message = f'{message} file "{md_input_path}"?'
            raise ValueError(message)

        missing_bib_identifiers = bibliographic_references.keys() - bib_identifiers.keys() - BUILTIN_IDENTIFIERS
        for missing_bib_identifier in missing_bib_identifiers:
            (md_input_path, character_number), *_ = bibliographic_references[missing_bib_identifier]
            line_number = _get_line_number_from_file_location((md_input_path, character_number))
            message = f'BIB identifier "{missing_bib_identifier}" referenced on line {line_number} of file "{md_input_path}" not found'
            if len(bib_input_paths) == 1:
                message = f'{message} in file "{bib_input_paths[0]}"'
            else:
                message = f'{message} in any of the {len(bib_input_paths)} BIB files referenced from file "{tex_input_path}"'
            if bib_identifiers:
                nearest_bib_identifier = _get_nearest_text(missing_bib_identifier, bib_identifiers.keys())
                (bib_input_path, character_number), *_ = bib_identifiers[nearest_bib_identifier]
                line_number = _get_line_number_from_file_location((bib_input_path, character_number))
                message = f'{message}; did you mean "{nearest_bib_identifier}" defined on line {line_number} of'
                if len(bib_input_paths) == 1:
                    message = f'{message} the same file?'
                else:
                    message = f'{message} file "{bib_input_path}"?'
            raise ValueError(message)

        unused_md_identifiers = md_identifiers.keys() - cross_references.keys()
        for unused_md_identifier in unused_md_identifiers:
            (md_input_path, character_number), *_ = md_identifiers[unused_md_identifier]
            line_number = _get_line_number_from_file_location((md_input_path, character_number))
            if not silent:
                message = f'Markdown identifier "{unused_md_identifier}" defined on line {line_number} of file "{md_input_path}" is unused'
                if len(md_input_paths) == 1:
                    message = f'{message} in file "{md_input_paths[0]}"'
                else:
                    message = f'{message} in any of the {len(md_input_paths)} markdown files referenced from file "{tex_input_path}"'
                _warning(message)

        unused_bib_identifiers = bib_identifiers.keys() - bibliographic_references.keys()
        for unused_bib_identifier in unused_bib_identifiers:
            (bib_input_path, character_number), *_ = bib_identifiers[unused_bib_identifier]
            line_number = _get_line_number_from_file_location((bib_input_path, character_number))
            if not silent:
                message = f'BIB identifier "{unused_bib_identifier}" defined on line {line_number} of file "{bib_input_path}" is unused'
                if len(md_input_paths) == 1:
                    message = f'{message} in file "{md_input_paths[0]}"'
                else:
                    message = f'{message} in any of the {len(md_input_paths)} markdown files referenced from file "{tex_input_path}"'
                _warning(message)

        if not silent:
            LOGGER.info(
                'Validated file "%s" that contains %d cross-references and %d bibliographic references',
                path, num_cross_references, num_bibliographic_references,
            )

    for file_type in file_types:
        if file_type in ('metadata', 'all', 'all-yaml'):
            schema = yamale.make_schema(SCHEMA_DIRECTORY / 'metadata.yml')
            for path in _find_files(file_types=['metadata']):
                validate_yaml_file(schema, path)
        if file_type in ('questions-yaml', 'all', 'all-yaml'):
            _convert_md_questions_to_yaml()
            schema = yamale.make_schema(SCHEMA_DIRECTORY / 'questions.yml')
            for path in _find_files(file_types=['questions-yaml']):
                validate_yaml_file(schema, path)
        if file_type in ('languages', 'all', 'all-yaml'):
            _fixup_languages()
            schema = yamale.make_schema(SCHEMA_DIRECTORY / 'language.yml')
            for path in _find_files(file_types=['languages']):
                validate_yaml_file(schema, path)
        if file_type in ('traceability-matrix', 'all', 'all-yaml'):
            schema = yamale.make_schema(SCHEMA_DIRECTORY / 'traceability-matrix.yml')
            for path in _find_files(file_types=['traceability-matrix']):
                validate_yaml_file(schema, path)
        if file_type in ('tex', 'all'):
            for path in _find_files(file_types=['tex']):
                validate_tex_file(path)
        if file_type in ('markdown', 'all'):
            # Collect the images without alternative texts in all files, so that we can report them all at once.
            images_without_alt_texts: Dict[FileLocation, str] = dict()
            tex_input_paths = list(_find_files(file_types=['tex']))
            for tex_input_path in tex_input_paths:
                md_input_paths = list(_find_files(file_types=['markdown'], tex_input_paths=[tex_input_path]))
                for md_input_path in md_input_paths:
                    _validate_variables_for_single_tex_file([md_input_path], tex_input_path)
                if tex_input_path == EXAMPLE_DOCUMENT:
                    LOGGER.info(
                        'Skipping the validation of %d markdown documents referenced from example document "%s"',
                        len(md_input_paths), tex_input_path,
                    )
                    continue
                for md_input_path in md_input_paths:
                    validate_markdown_file(md_input_path, tex_input_path)
                    for location, source in _get_images_without_alt_texts_from_markdown_file(md_input_path):
                        images_without_alt_texts[location] = source
            _validate_variables_for_many_tex_files(tex_input_paths)
            # Images without alternative texts are only allowed in the example document, which shows how figures without
            # the attribute `alt` look, so that they can't hide behind the captions or file names that are used instead.
            if images_without_alt_texts:
                if len(images_without_alt_texts) == 1:
                    message_lines = ['The following image has no alternative text:']
                else:
                    message_lines = [f'The following {len(images_without_alt_texts)} images have no alternative text:']
                for location, source in sorted(images_without_alt_texts.items()):
                    md_input_path, _ = location
                    line_number = _get_line_number_from_file_location(location)
                    message_lines.append(f'- Image "{source}" on line {line_number} of file "{md_input_path}"')
                message_lines.append(
                    'Please add an alternative text to each image as {alt="..."}. Alternative texts are required for '
                    "accessibility: readers who can't see the images, such as users of screen readers, receive the "
                    'alternative texts instead.'
                )
                raise ValueError('\n'.join(message_lines))


def _convert_eps_files_to_pdf() -> None:
    for input_path in _find_files(file_types=['eps']):
        output_path = input_path.parent / f'{input_path.stem}-eps-converted-to.pdf'
        if not output_path.exists():
            _run_command('epstopdf', f'{input_path}', f'{output_path}')
            LOGGER.info('Converted file "%s" to "%s"', input_path, output_path)


def _convert_xlsx_files_to_pdf() -> None:
    for input_path in _find_files(file_types=['xlsx']):
        output_path = input_path.with_suffix('.pdf')
        if not output_path.exists():
            _run_command('libreoffice', '--headless', '--convert-to', 'pdf', f'{input_path}', '--outdir', f'{output_path.parent}')
            LOGGER.info('Converted file "%s" to "%s"', input_path, output_path)


def _answer_number_to_letter(number: Union[int, str]) -> str:
    return {'1': 'a', '2': 'b', '3': 'c', '4': 'd', '5': 'e'}.get(str(number), str(number))


def _read_md_questions(input_files: Iterable[Path]) -> Iterable[Tuple[int, Dict]]:
    question_number = 1

    for input_file in input_files:

        question: Optional[Dict] = None
        section: Optional[str] = None
        section_line_numbers = []
        heading_line_number: Optional[int] = None

        with input_file.open('rt') as f:
            input_md_lines = f.read().splitlines()

        def finish_section():
            assert question is not None
            assert section is not None
            assert heading_line_number is not None
            if not section_line_numbers:
                raise ValueError(f'An empty section in file "{input_file}" below line {heading_line_number+1}')
            section_lines = [input_md_lines[index] for index in section_line_numbers]
            section_text = '\n'.join(section_lines)
            line_range = f'{heading_line_number+1}-{max(section_line_numbers)+1}'
            if section == 'metadata':
                input_yaml = yaml.safe_load(section_text)
                if 'lo' not in input_yaml:
                    raise ValueError(f'Missing YAML key "lo" in file "{input_file}" on lines {line_range}')
                question['learning-objective'] = input_yaml['lo']
                if 'k-level' not in input_yaml:
                    raise ValueError(f'Missing YAML key "k-level" in file "{input_file}" on lines {line_range}')
                question['k-level'] = input_yaml['k-level']
                if 'points' not in input_yaml:
                    raise ValueError(f'Missing YAML key "points" in file "{input_file}" on lines {line_range}')
                question['number-of-points'] = input_yaml['points']
                question['additional'] = input_yaml.get('additional', False)

                def normalize_correct_answers(correct: Union[List[Union[str, int]], str, int]) -> List[str]:
                    def normalize_correct_answer(correct: Union[str, int]) -> Iterable[str]:
                        if isinstance(correct, str):
                            for letter in correct:
                                if letter in (' ', ',', '.', ')'):
                                    continue
                                if letter not in ('a', 'b', 'c', 'd', 'e', '1', '2', '3', '4', '5'):
                                    raise ValueError(
                                        f'Expected a letter a-e or a number 1-5 in YAML key "correct" in file "{input_file}" '
                                        f'on lines {line_range}, got "{correct}"'
                                    )
                                if letter in ('1', '2', '3', '4', '5'):
                                    yield _answer_number_to_letter(int(letter))
                                else:
                                    yield letter
                        elif isinstance(correct, int):
                            if correct not in (1, 2, 3, 4, 5):
                                raise ValueError(
                                    f'Expected a number 1-5 in YAML key "correct" in file "{input_file}" '
                                    f'on lines {line_range}, got "{correct}"'
                                )
                            correct = _answer_number_to_letter(correct)
                            yield correct
                        else:
                            assert False

                    if isinstance(correct, (str, int)):
                        return list(normalize_correct_answer(correct))
                    elif isinstance(correct, list):
                        return list(chain(*[normalize_correct_answer(correct_answer) for correct_answer in correct]))
                    else:
                        raise ValueError(
                            f'Expected a letter, a number, or a list in YAML key "correct" in file "{input_file}" '
                            f'on lines {line_range}, got "{correct}" of type "{type(correct)}"'
                        )
                if 'correct' in input_yaml:
                    question['correct'] = normalize_correct_answers(input_yaml['correct'])
            elif section == 'question':
                question['question'] = section_text
            elif section == 'answers':
                answers = {}
                for answer_match in QUESTIONS_ANSWER_REGEXP.finditer(section_text):
                    answer_number = answer_match.group('number_or_letter')
                    answer_letter = _answer_number_to_letter(answer_number)
                    answer_text = answer_match.group('text').strip()
                    answers[answer_letter] = answer_text
                question['answers'] = answers
            elif section == 'explanation':
                question['explanation'] = section_text
            else:
                raise ValueError(f'Unknown section "{section}" in file "{input_file}" on lines {line_range}')
            section_line_numbers.clear()

        for line_number, line in enumerate(input_md_lines):
            # Check whether a new question has started.
            metadata_match = QUESTIONS_METADATA_REGEXP.fullmatch(line)
            if question is None and not metadata_match:
                if not line.strip():
                    continue
                raise ValueError(f'Unexpected line {line_number+1} of file "{input_file}": "{line}"; expected "# metadata" or similar')
            if metadata_match:
                if section is not None:
                    finish_section()
                if question is not None:
                    yield question_number, question
                    question_number += 1
                question = {}
                section = 'metadata'
                heading_line_number = line_number
                continue

            # Check whether a new section has started.
            question_match = QUESTIONS_QUESTION_REGEXP.fullmatch(line)
            answers_match = QUESTIONS_ANSWERS_REGEXP.fullmatch(line)
            explanation_match = QUESTIONS_EXPLANATION_REGEXP.fullmatch(line)
            if question_match:
                finish_section()
                section = 'question'
                heading_line_number = line_number
                continue
            if answers_match:
                finish_section()
                section = 'answers'
                heading_line_number = line_number
                continue
            if explanation_match:
                finish_section()
                section = 'explanation'
                heading_line_number = line_number
                continue

            # Otherwise, accumulate the lines.
            section_line_numbers.append(line_number)

        if section is not None:
            finish_section()
        if question is not None:
            yield question_number, question
            question_number += 1


def _get_sample_exam_markdown_paths(input_path: Path) -> List[Path]:
    _convert_yaml_questions_to_md()
    question_yaml_input_paths = [
        nested_path
        for nested_path in _get_flat_references_from_tex_file(input_path, include_sources=False)
        if QUESTIONS_YAML_REGEXP.fullmatch(nested_path.name)
    ]
    return [question_yaml_input_path.with_suffix('.md') for question_yaml_input_path in question_yaml_input_paths]


def _cluster_files(input_paths: Iterable[Path]) -> Iterable[Tuple[Path, List[Path]]]:
    clusters = defaultdict(lambda: list())
    for input_path in input_paths:
        clusters[input_path.parent].append(input_path)
    for parent_directory in sorted(clusters):
        input_paths = sorted(clusters[parent_directory])
        yield parent_directory, input_paths


def _convert_md_questions_to_yaml() -> None:
    for parent_directory, input_paths in _cluster_files(_find_files(['questions-markdown'])):
        output_path = parent_directory / 'questions.yml'
        if output_path.exists():
            output_path_modification_time = output_path.stat().st_mtime
            if all(input_path.stat().st_mtime <= output_path_modification_time for input_path in input_paths):
                _warning('Skipping creation of existing file "%s"', output_path)
                continue

        formatted_input_paths = ', '.join(f'"{input_path}"' for input_path in input_paths)
        output_yaml = {'questions': dict(_read_md_questions(input_paths))}

        if not output_yaml:
            _warning('Found no questions in files %s, skipping creation of empty file "%s"', formatted_input_paths, output_path)
        else:
            with output_path.open('wt') as f:
                print('questions:', file=f)
                for question_number, question in sorted(output_yaml['questions'].items()):
                    print(f'  {question_number}:', file=f)
                    print(f'    learning-objective: {json.dumps(question["learning-objective"], ensure_ascii=False)}', file=f)
                    print(f'    k-level: {json.dumps(question["k-level"], ensure_ascii=False)}', file=f)
                    print(f'    number-of-points: {json.dumps(question["number-of-points"], ensure_ascii=False)}', file=f)
                    print(f'    question: {json.dumps(question["question"], ensure_ascii=False)}', file=f)
                    if 'answers' in question:
                        print(f'    answers: {json.dumps(question["answers"], ensure_ascii=False)}', file=f)
                    if 'correct' in question:
                        print(f'    correct: {json.dumps(question["correct"], ensure_ascii=False)}', file=f)
                    print(f'    explanation: {json.dumps(question["explanation"], ensure_ascii=False)}', file=f)
                    print(f'    additional: {"true" if "additional" in question and question["additional"] else "false"}', file=f)
                LOGGER.info('Converted files %s to "%s"', formatted_input_paths, output_path)


def _convert_yaml_questions_to_md(force_overwrite: bool = False) -> None:
    for input_path in _find_files(['questions-yaml']):
        output_path = input_path.with_suffix('.md')
        if not force_overwrite and output_path.exists() and input_path.stat().st_mtime <= output_path.stat().st_mtime:
            _warning('Skipping creation of existing file "%s"', output_path)
            continue

        with input_path.open('rt') as f:
            input_yaml_text = f.read()
        input_yaml = yaml.safe_load(input_yaml_text)

        def question_sort_key(question_item: Tuple[int, Dict]):
            question_number, question = question_item
            # Always sort additional questions the last in the Markdown output.
            is_additional = question.get('additional', False)
            return (1 if is_additional else 0, question_number)

        with output_path.open('wt') as f:
            for question_index, (question_number, question) in enumerate(sorted(input_yaml['questions'].items(), key=question_sort_key)):
                if question_index > 0:
                    print(file=f)
                print('# metadata', file=f)
                print(f'lo: {question["learning-objective"]}', file=f)
                print(f'k-level: {question["k-level"]}', file=f)
                print(f'points: {question["number-of-points"]}', file=f)
                if 'correct' in question:
                    print(f'correct: {question["correct"]}', file=f)
                print(f'additional: {"true" if "additional" in question and question["additional"] else "false"}', file=f)
                print(file=f)
                print('## question', file=f)
                print(question['question'].rstrip('\r\n'), file=f)
                print(file=f)
                if 'answers' in question:
                    print('## answers', file=f)
                    for answer_letter, answer in sorted(question['answers'].items()):
                        answer = str(answer).rstrip('\r\n')
                        print(f'{answer_letter}) {answer}', file=f)
                    print(file=f)

                def normalize_justification(justification: str) -> str:
                    def repl(match: re.Match) -> str:
                        number_or_letter = match.group('number_or_letter')
                        text = match.group('text')
                        return f'{number_or_letter}) {text}\n'

                    return QUESTIONS_ANSWER_REGEXP.sub(repl, justification)

                print('## justification', file=f)
                print(normalize_justification(question['explanation'].rstrip('\r\n')), file=f)
            LOGGER.info('Converted file "%s" to "%s"', input_path, output_path)


@lru_cache(maxsize=None)
def _changed_paths(base_branch='origin/main') -> List[Path]:
    if CURRENT_REPOSITORY is None:
        return []
    base_commit = CURRENT_REPOSITORY.commit(base_branch)
    head_commit = CURRENT_REPOSITORY.head.commit
    changed_paths = []
    for diff in base_commit.diff(head_commit):
        if diff.change_type in ('A', 'M'):
            changed_paths.append((Path(CURRENT_REPOSITORY.git_dir) / '..' / diff.b_path).resolve())
    return changed_paths


def _should_do_full_compile() -> bool:
    if CURRENT_REPOSITORY is None:
        return False
    try:
        branch_name = CURRENT_REPOSITORY.active_branch.name
        return branch_name == 'main'
    except TypeError:  # if HEAD is detached
        return False


@contextmanager
def _change_directory(new_path):
    original_path = os.getcwd()
    try:
        os.chdir(new_path)
        yield
    finally:
        os.chdir(original_path)


def _get_metadata_path(input_path: Path, action: str) -> Optional[Path]:
    metadata_paths = list(_find_files(file_types=['metadata'], tex_input_paths=[input_path]))
    if len(metadata_paths) == 0:
        if action:
            _warning('Found no metadata of file "%s" when trying to %s', input_path, action)
        return None
    if len(metadata_paths) > 1:
        if action:
            formatted_paths = ', '.join(f'"{path}"' for path in sorted(metadata_paths))
            _warning('Found multiple metadata (%s) of file "%s" when trying to %s', formatted_paths, input_path, action)
        return None
    metadata_path, = metadata_paths
    return metadata_path


def _get_metadata_yaml(input_path: Path, action: str) -> Optional[Dict[str, Any]]:
    metadata_path = _get_metadata_path(input_path, action)
    if metadata_path is None:
        return None
    with metadata_path.open('rt') as f:
        metadata_yaml_text = f.read()
    return yaml.safe_load(metadata_yaml_text)


def _should_compile_tex_file_to_pdf(input_path: Path) -> bool:
    if (input_path.parent / input_path.stem / 'NO_PDF').exists():
        return False

    metadata_yaml = _get_metadata_yaml(input_path, 'determine whether it should be compiled to PDF; will compile')
    if metadata_yaml is None:
        return True

    if 'pdf-output' in metadata_yaml:
        pdf_output = bool(metadata_yaml['pdf-output'])
        return pdf_output

    return True


def _is_release_version(version: str) -> bool:
    return version.lower().strip() == 'release'


def _should_compile_tex_file_to_html(input_path: Path) -> bool:
    if (input_path.parent / input_path.stem / 'NO_HTML').exists():
        return False

    metadata_yaml = _get_metadata_yaml(input_path, 'determine whether it should be compiled to HTML; will not compile')
    if metadata_yaml is None:
        return False

    if 'html-output' in metadata_yaml:
        html_output = bool(metadata_yaml['html-output'])
        return html_output
    if 'version' in metadata_yaml:
        version = str(metadata_yaml['version'])
        return _is_release_version(version)

    return False


def _should_compile_tex_file_to_epub(input_path: Path) -> bool:
    if (input_path.parent / input_path.stem / 'NO_EPUB').exists():
        return False
    if (input_path.parent / input_path.stem / 'NO_HTML').exists():
        return False

    metadata_yaml = _get_metadata_yaml(input_path, 'determine whether it should be compiled to EPUB; will not compile')
    if metadata_yaml is None:
        return False

    if 'epub-output' in metadata_yaml:
        epub_output = bool(metadata_yaml['epub-output'])
        return epub_output
    if 'html-output' in metadata_yaml:
        html_output = bool(metadata_yaml['html-output'])
        return html_output
    if 'version' in metadata_yaml:
        version = str(metadata_yaml['version'])
        return _is_release_version(version)

    return False


def _should_compile_tex_file_to_docx(input_path: Path) -> bool:
    if (input_path.parent / input_path.stem / 'NO_DOCX').exists():
        return False

    if _is_sample_exam_answers(input_path):
        return False

    metadata_yaml = _get_metadata_yaml(input_path, 'determine whether it should be compiled to DOCX; will not compile')
    if metadata_yaml is None:
        return False

    if 'docx-output' in metadata_yaml:
        docx_output = bool(metadata_yaml['docx-output'])
        return docx_output
    if 'version' in metadata_yaml:
        version = str(metadata_yaml['version'])
        return not _is_release_version(version)

    return False


def _is_sample_exam_questions(input_path: Path) -> bool:
    return 'questions' in input_path.name


def _is_sample_exam_answers(input_path: Path) -> bool:
    return 'answers' in input_path.name


@lru_cache(maxsize=None)
def _get_document_type(input_path: Path) -> Optional[str]:
    metadata_yaml = _get_metadata_yaml(input_path, 'determine the document type')
    if metadata_yaml is None:
        return None

    document_type = str(metadata_yaml.get('type', '')).strip().lower()
    return document_type


def _is_syllabus(input_path: Path) -> bool:
    if 'syllabus' in input_path.name:
        return True

    document_type = _get_document_type(input_path)
    if document_type is None:
        return False
    return document_type in {'syllabus', 'sylabus'}


def _is_accreditation_guidelines(input_path: Path) -> bool:
    if 'accreditation-guidelines' in input_path.name:
        return True

    document_type = _get_document_type(input_path)
    if document_type is None:
        return False
    return document_type == 'accreditation guidelines'


def _should_compile_tex_file_to_md(input_path: Path) -> bool:
    if _is_sample_exam_questions(input_path):
        return True

    if _is_syllabus(input_path):
        return True

    if _is_accreditation_guidelines(input_path):
        return True

    return False


def _get_project_name(input_path: Path) -> str:
    basename = input_path.stem
    if input_path == EXAMPLE_DOCUMENT:
        return basename
    metadata_yaml = _get_metadata_yaml(input_path, f'determine the project name; will use "{basename}"')
    if metadata_yaml is None:
        return basename

    organization = metadata_yaml.get('organization', 'ISTQB®').replace('®', '').strip()
    code = metadata_yaml.get('code', 'CODE').strip()
    document_type = metadata_yaml.get('type', 'TYPE').strip()
    if _is_sample_exam_questions(input_path):
        document_type = f'{document_type} Questions'
    elif _is_sample_exam_answers(input_path):
        document_type = f'{document_type} Answers'
    version = metadata_yaml.get('version', 'VERSION').strip()
    language = metadata_yaml.get('language', 'en').upper().strip()
    project_name = f'{organization}-{code}-{document_type}-{version}-{language}'
    return project_name


def _validate_log_file(input_path: Path) -> None:
    with input_path.open('rb') as f:
        log_text = f.read().decode('utf8', 'ignore')
    unprinted_references = [
        f'"{match.group("cite_key")}"'
        for match
        in PDFTEX_UNPRINTED_REFERENCES.finditer(log_text)
    ]
    if unprinted_references:
        raise ValueError(
            f'The BIB entry for the citation{"s" if len(unprinted_references) > 1 else ""} {", ".join(unprinted_references)} '
            'matches no known reference type (Standards, ISTQB Documents, Books, Articles, Web Pages, and Glossary References). '
            'To see how the the BIB entries should be formatted, see Section 1.14 (References) of the example document '
            '<https://github.com/istqborg/istqb_product_base/releases/download/latest/example-document.pdf>'
        )


def _find_document_metadata(input_path: Path) -> Optional[int]:
    """
    Find the line number of the first `\\DocumentMetadata` outside comments in a TeX file, if any.
    """
    with input_path.open('rt') as f:
        for line_number, line in enumerate(f, start=1):
            line = TEX_COMMENT_REGEXP.sub(r'\g<backslashes>', line)
            if DOCUMENT_METADATA_REGEXP.search(line) is not None:
                return line_number
    return None


def _get_document_metadata(input_path: Path) -> str:
    """
    Produce `\\DocumentMetadata` for a TeX file that will produce tagged PDF that conforms to PDF/UA-2.

    See also <https://github.com/istqborg/istqb_product_base/issues/152#issuecomment-5715946481>.
    """
    keys = ['pdfversion=2.0', 'pdfstandard=ua-2', 'tagging=on']
    metadata_yaml = _get_metadata_yaml(input_path, 'determine the language of the document for \\DocumentMetadata; will not specify it')
    if metadata_yaml is not None and 'language' in metadata_yaml:
        language = str(metadata_yaml['language']).strip()
        if BCP_47_LANGUAGE_TAG_REGEXP.fullmatch(language):
            keys.insert(0, f'lang={language}')
        else:
            _warning('Language "%s" of file "%s" is not a valid BCP 47 language tag; will not specify it in \\DocumentMetadata',
                     language, input_path)
    return f'\\DocumentMetadata{{{",".join(keys)}}}'


def _get_job_name(input_path: Path, html_mode: bool = False) -> str:
    return f'{input_path.stem}-html' if html_mode else input_path.stem


def _get_latexmk_arguments(input_path: Path, html_mode: bool = False) -> List[str]:
    # Execute `\DocumentMetadata` before the TeX file, see also file `latexmkrc`. TeX files must not specify their own
    # `\DocumentMetadata`, which is checked in `_validate_files()`. Since the TeX file is then input by `\input`, we also
    # need to specify the job name, so that it is not taken from the first file that is input.
    document_metadata = _get_document_metadata(input_path)
    LOGGER.debug('Adding %s to file "%s"', document_metadata, input_path)
    pretex = document_metadata
    if html_mode:
        # Compile a tagged PDF file for HTML and EPUB rather than for printing, see section "HTML mode" in the class
        # istqb. The separate job name keeps the PDF file for printing and the auxiliary files apart.
        pretex = f'{pretex}\\def\\istqbhtmlmode{{}}'
    job_name = _get_job_name(input_path, html_mode)
    return ['-r', f'{LATEXMKRC}', f'-jobname={job_name}', f'-pretex={pretex}', f'{input_path}']


def _run_latexmk(input_path: Path, previous_continuous: bool = False, html_mode: bool = False) -> Optional[int]:
    """
    Compile a TeX file to tagged PDF with latexmk, producing a PDF file named after the job, see `_get_job_name()`.

    In HTML mode, the PDF file is intended for deriving HTML and EPUB. Return the exit status of latexmk if it failed and
    `None` otherwise.
    """
    latexmk_arguments = _get_latexmk_arguments(input_path, html_mode)
    if previous_continuous:
        _run_command('latexmk', '-pvc', *latexmk_arguments, timeout=None)
    else:
        # Keep the messages of latexmk, such as the reasons for each run of LuaLaTeX, next to the log files of LuaLaTeX,
        # see also the file `latexmkrc`.
        latexmk_log_path = Path(f'{_get_job_name(input_path, html_mode)}.latexmk.log')
        try:
            latexmk_log_path.write_bytes(_run_command('latexmk', *latexmk_arguments, timeout=LATEXMK_TIMEOUT))
        except (CalledProcessError, subprocess.TimeoutExpired) as e:
            latexmk_log_path.write_bytes(e.output or b'')
            # A timeout fails the compilation of this file only, so that the other files are still compiled.
            output = (e.output or b'').decode(errors='ignore')
            if isinstance(e, subprocess.TimeoutExpired):
                returncode = TIMEOUT_EXIT_STATUS
                message_parts = ['Compiling the file "%s" took longer than %d seconds and was stopped after the following output:\n\n%s']
                message_arguments = [input_path, LATEXMK_TIMEOUT, output]
            else:
                returncode = e.returncode
                message_parts = ['Compiling the file "%s" returned non-zero exit status %d and the following output:\n\n%s']
                message_arguments = [input_path, returncode, output]
            try:
                extra_info = '\n'.join(
                    line
                    for line
                    in _run_command('texlogfilter', '--no-box', f'{_get_job_name(input_path, html_mode)}.log', text=True).splitlines()
                    if not TEXLOGFILTER_FORBIDDEN_LINES.search(line)
                )
                message_parts.append('Here is some extra information about the potential causes of the issue:\n\n%s')
                message_arguments.append(extra_info)
            except CalledProcessError:
                pass
            message = '\n\n'.join(message_parts)
            LOGGER.error(f'{message}\n', *message_arguments)
            return returncode
    return None


def _compile_tex_file_to_pdf(input_path: Path, previous_continuous: bool) -> Union[int, Optional[Path]]:
    if not _should_compile_tex_file_to_pdf(input_path):
        return
    returncode = _run_latexmk(input_path, previous_continuous)
    if returncode is not None:
        return returncode
    project_name = _get_project_name(input_path)
    output_path = Path(f'{project_name}.pdf')
    input_path.with_suffix('.pdf').rename(output_path)
    return output_path


def _derive_html_from_pdf(pdf_path: Path, html_path: Path, css_path: Optional[Path] = None) -> Optional[int]:
    """
    Derive HTML from a tagged PDF file with PDFToolkit, see file `pdftoolkit/pdf-to-html.php`.

    The HTML file is self-contained: figures are embedded as `data:` URIs. If `css_path` is given, also write the
    stylesheets that LaTeX attached to the PDF file to it. Return a non-zero exit status if the derivation failed or
    if PDFToolkit reported an unexpected diagnostic, and `None` otherwise.
    """
    html_path.parent.mkdir(parents=True, exist_ok=True)
    arguments = ['php', f'{PDFTOOLKIT_DRIVER}', f'{pdf_path}', f'{html_path}']
    if css_path is not None:
        arguments.append(f'{css_path}')
    try:
        result = subprocess.run(arguments, capture_output=True, text=True, timeout=HTML_TIMEOUT)
    except subprocess.TimeoutExpired:
        LOGGER.error('Deriving HTML from file "%s" took longer than %d seconds and was stopped.\n', pdf_path, HTML_TIMEOUT)
        return TIMEOUT_EXIT_STATUS
    if result.returncode not in (0, 2):
        LOGGER.error(
            'Deriving HTML from file "%s" returned non-zero exit status %d and the following output:\n\n%s\n',
            pdf_path, result.returncode, result.stderr,
        )
        return result.returncode
    report = json.loads(result.stdout)
    for diagnostic in report['diagnostics']:
        log = LOGGER.debug if diagnostic['expected'] else LOGGER.error
        log(
            'PDFToolkit reported diagnostic "%s" for file "%s": %s (source: %s)',
            diagnostic['code'], pdf_path, diagnostic['message'], diagnostic['source'],
        )
    if result.returncode != 0:
        return result.returncode
    return None


def _convert_derived_html(input_path: Path, html_path: Path, output_path: Path, *arguments: str) -> Optional[int]:
    """
    Convert HTML derived from tagged PDF to another format with pandoc and the reader `pandoc/istqb-html.lua`.

    The reader cleans up the HTML from PDFToolkit, e.g. it keeps MathML and drops page numbers, and the stylesheet
    `pandoc/istqb.css` reproduces the design of the PDF documents. Return a non-zero exit status on failure and `None`
    otherwise.
    """
    try:
        result = subprocess.run([
            'pandoc', f'--from={PANDOC_HTML_READER}', f'--css={PANDOC_CSS}', *arguments, f'--output={output_path}',
            f'{html_path}',
        ], capture_output=True, text=True, timeout=HTML_TIMEOUT)
    except subprocess.TimeoutExpired:
        LOGGER.error('Converting file "%s" with pandoc took longer than %d seconds and was stopped.\n', html_path, HTML_TIMEOUT)
        return TIMEOUT_EXIT_STATUS
    if result.returncode != 0:
        LOGGER.error(
            'Converting file "%s" with pandoc returned non-zero exit status %d and the following output:\n\n%s\n',
            html_path, result.returncode, result.stderr,
        )
        return result.returncode
    for line in result.stderr.splitlines():
        LOGGER.warning('Pandoc reported for file "%s": %s', input_path, line)
    return None


def _get_html_mode_pdf_path(input_path: Path) -> Path:
    return input_path.with_name(f'{_get_job_name(input_path, html_mode=True)}.pdf')


def _prepare_html_mode_pdf(input_path: Path, from_existing_pdf: bool) -> Optional[int]:
    """
    Compile the tagged PDF file in HTML mode, from which HTML and EPUB are derived, or check that it exists.

    With `from_existing_pdf`, the PDF file must have been compiled before, e.g. with the command `compile-tex-to-html-pdf`
    in another CI job. Return a non-zero exit status on failure and `None` otherwise.
    """
    if not from_existing_pdf:
        return _run_latexmk(input_path, html_mode=True)
    pdf_path = _get_html_mode_pdf_path(input_path)
    if not pdf_path.exists():
        LOGGER.error('File "%s" does not exist; compile it with the command `compile-tex-to-html-pdf` first.\n', pdf_path)
        return 1
    return None


def _should_compile_tex_file_to_html_or_epub(input_path: Path) -> bool:
    return _should_compile_tex_file_to_html(input_path) or bool(_should_compile_tex_file_to_epub(input_path))


def _compile_tex_file_to_html_pdf(input_path: Path) -> Union[int, Optional[Path]]:
    """
    Compile a TeX file to the tagged PDF file in HTML mode, if it should be compiled to HTML or EPUB.

    Afterwards, the commands `compile-tex-to-html` and `compile-tex-to-epub` can derive HTML and EPUB from the PDF file
    with the option `--from-existing-pdf`, without compiling it again.
    """
    if not _should_compile_tex_file_to_html_or_epub(input_path):
        return None
    returncode = _run_latexmk(input_path, html_mode=True)
    if returncode is not None:
        return returncode
    return _get_html_mode_pdf_path(input_path)


def _compile_tex_file_to_html(input_path: Path, output_directory: Path, from_existing_pdf: bool = False) -> Union[int, Optional[Path]]:
    if not _should_compile_tex_file_to_html(input_path):
        return
    returncode = _prepare_html_mode_pdf(input_path, from_existing_pdf)
    if returncode is not None:
        return returncode
    pdf_path = _get_html_mode_pdf_path(input_path)
    project_name = _get_project_name(input_path)
    output_path = output_directory / project_name / input_path.with_suffix('.html').name
    output_path.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory() as build_directory_name:
        build_directory = Path(build_directory_name)
        html_path = build_directory / input_path.with_suffix('.html').name
        css_path = build_directory / 'latex.css'
        returncode = _derive_html_from_pdf(pdf_path, html_path, css_path)
        if returncode is not None:
            return returncode
        # A single self-contained HTML file with the stylesheets and the figures embedded.
        returncode = _convert_derived_html(
            input_path, html_path, output_path, '--to=html5', '--standalone', '--embed-resources',
            f'--css={css_path}', f'--css={PANDOC_HTML_CSS}', f'--lua-filter={PANDOC_HTML_FILTER}',
        )
        if returncode is not None:
            return returncode
    return output_path


def _get_epub_metadata(input_path: Path, project_name: str, html: str) -> Dict[str, Any]:
    """
    Produce the metadata of an EPUB document that pandoc doesn't take from the HTML document it is derived from.

    Pandoc takes the title and the language from the HTML document. The accessibility metadata follow EPUB
    Accessibility 1.1, see <https://www.w3.org/TR/epub-a11y-11/#sec-discovery>.
    """
    metadata_yaml = _get_metadata_yaml(input_path, 'determine the creator of the EPUB document; will use "ISTQB®"') or {}
    has_images = '<img ' in html
    has_math = '<math' in html
    features = ['structuralNavigation', 'tableOfContents', 'readingOrder', 'displayTransformability']
    summary = [
        'This publication was derived from a tagged PDF document.',
        'It can be navigated by its headings and its table of contents, and its text can be resized and restyled.',
    ]
    if has_images:
        features.append('alternativeText')
        summary.append('Figures have alternative texts.')
    if has_math:
        features.append('MathML')
        summary.append('Formulas are in MathML.')
    return {
        'identifier': f'urn:istqb:{project_name}',
        'creator': str(metadata_yaml.get('organization', 'ISTQB®')),
        'accessModes': ['textual', 'visual'] if has_images else ['textual'],
        'accessModeSufficient': ['textual'],
        'accessibilityFeatures': features,
        'accessibilityHazards': ['none'],
        'accessibilitySummary': ' '.join(summary),
    }


def _compile_tex_file_to_epub(input_path: Path, output_directory: Path, from_existing_pdf: bool = False) -> Union[int, Optional[Path]]:
    if not _should_compile_tex_file_to_epub(input_path):
        return
    returncode = _prepare_html_mode_pdf(input_path, from_existing_pdf)
    if returncode is not None:
        return returncode
    project_name = _get_project_name(input_path)
    pdf_path = _get_html_mode_pdf_path(input_path)
    output_path = output_directory / f'{project_name}.epub'
    with TemporaryDirectory() as build_directory_name:
        build_directory = Path(build_directory_name)
        html_path = build_directory / input_path.with_suffix('.html').name
        css_path = build_directory / 'latex.css'
        returncode = _derive_html_from_pdf(pdf_path, html_path, css_path)
        if returncode is not None:
            return returncode
        metadata_path = build_directory / 'metadata.yml'
        with metadata_path.open('wt') as f:
            metadata = _get_epub_metadata(input_path, project_name, html_path.read_text())
            yaml.safe_dump(metadata, f, allow_unicode=True)
        cover_path = build_directory / 'cover.png'
        _run_command('pdftocairo', '-png', '-singlefile', '-f', '1', '-l', '1', '-scale-to', '1600', f'{pdf_path}',
                     f'{cover_path.with_suffix("")}')
        returncode = _convert_derived_html(
            input_path, html_path, output_path, '--to=epub3', '--split-level=1', '--toc-depth=3', '--epub-title-page=false',
            f'--epub-cover-image={cover_path}', f'--css={css_path}', f'--metadata-file={metadata_path}',
        )
        if returncode is not None:
            return returncode
    return output_path


def _compile_tex_file_to_docx(input_path: Path, output_directory: Path) -> Optional[Path]:
    if not _should_compile_tex_file_to_docx(input_path):
        return

    # Collect files referenced from the TeX file.
    markdown_texts = []
    for nested_path in _get_flat_references_from_tex_file(input_path, include_sources=False):
        if MARKDOWN_REGEXP.search(nested_path.name):
            with nested_path.open('rt') as f:
                markdown_text = f.read()
                markdown_texts.append(markdown_text)
        elif YAML_REGEXP.search(nested_path.name):
            if QUESTIONS_YAML_REGEXP.fullmatch(nested_path.name):
                with nested_path.with_suffix('.md').open('rt') as f:
                    markdown_text = f.read()
                    markdown_texts.append(markdown_text)
            else:
                with nested_path.open('rt') as f:
                    markdown_text = f'``` yml\n{f.read()}\n```'
                    markdown_texts.append(markdown_text)
        elif BIB_REGEXP.search(nested_path.name):
            with nested_path.open('rt') as f:
                markdown_text = f'``` bib\n{f.read()}\n```'
                markdown_texts.append(markdown_text)

    # Convert the collected files to DOCX.
    markdown_text = '\n\n'.join(markdown_texts)
    pandoc_from_format = '+'.join([PANDOC_INPUT_FORMAT, *PANDOC_EXTENSIONS])
    project_name = _get_project_name(input_path)
    output_path = output_directory / f'{project_name}.docx'
    with NamedTemporaryFile('wt', delete=False) as f:
        print(markdown_text, file=f)
        f.close()
        _run_command('pandoc', '-f', f'{pandoc_from_format}', '-i', f'{f.name}', '-o', f'{output_path}')
        os.unlink(f.name)

    return output_path


def _get_markdown_output_name(input_path: Path) -> str:
    metadata_yaml = _get_metadata_yaml(input_path, 'determine the Markdown output name')
    if metadata_yaml is None:
        output_stem = input_path.stem
    else:
        code = str(metadata_yaml.get('code', input_path.stem))
        document_type = str(metadata_yaml.get('type', ''))
        language = str(metadata_yaml.get('language', 'en'))
        output_stem_buffer = [code, document_type]
        if language and language != 'en':
            output_stem_buffer.append(language)
        output_stem = '-'.join(
            re.sub(r'\s+', '-', name_segment.strip().lower())
            for name_segment
            in output_stem_buffer
        )
    output_name = f'{output_stem}.md'
    return output_name


def _is_unnumbered_markdown_heading(attributes: Optional[str]) -> bool:
    if not attributes:
        return False
    return '-}' in attributes or '.unnumbered' in attributes


def _is_learning_objectives_heading(attributes: Optional[str]) -> bool:
    return bool(attributes and '.learning-objectives' in attributes)


def _title_has_number_prefix(title: str, number: str) -> bool:
    number_prefix = re.escape(number)
    return bool(re.match(rf'^{number_prefix}(?=\s|$|[–-])', title))


def _rewrite_learning_objectives_block(lines: List[str], chapter_number: int) -> List[str]:
    rewritten_lines = []
    subchapter_number = 0
    learning_objective_number = 0
    top_level_indent: Optional[int] = None

    for line in lines:
        list_item_match = MARKDOWN_LIST_ITEM_REGEXP.fullmatch(line)
        if list_item_match is None:
            rewritten_lines.append(line)
            continue

        indent = list_item_match.group('indent')
        text = list_item_match.group('text')
        indent_length = len(indent)
        if top_level_indent is None:
            top_level_indent = indent_length

        if indent_length == top_level_indent:
            subchapter_number += 1
            learning_objective_number = 0
            rewritten_lines.append(f'- {chapter_number}.{subchapter_number} {text}')
        else:
            learning_objective_number += 1
            rewritten_lines.append(f'   - {chapter_number}.{subchapter_number}.{learning_objective_number} {text}')

    return rewritten_lines


def _rewrite_syllabus_markdown(markdown_text: str) -> str:
    lines = markdown_text.splitlines()
    rewritten_lines = []

    chapter_number = -1
    subchapter_number = 0
    subsubchapter_number = 0

    line_number = 0
    while line_number < len(lines):
        line = lines[line_number]
        heading_match = MARKDOWN_HEADING_REGEXP.fullmatch(line)
        if heading_match is None:
            rewritten_lines.append(line)
            line_number += 1
            continue

        hashes = heading_match.group('hashes')
        title = heading_match.group('title')
        attributes = heading_match.group('attrs') or ''
        level = len(hashes)

        formatted_title = title
        if level == 1:
            subchapter_number = 0
            subsubchapter_number = 0
            if not _is_unnumbered_markdown_heading(attributes):
                chapter_number += 1
                heading_number = str(chapter_number)
                if not _title_has_number_prefix(title, heading_number):
                    formatted_title = f'{heading_number} {title}'
        elif level == 2 and chapter_number >= 0 and not _is_unnumbered_markdown_heading(attributes):
            subchapter_number += 1
            subsubchapter_number = 0
            heading_number = f'{chapter_number}.{subchapter_number}'
            if not _title_has_number_prefix(title, heading_number):
                formatted_title = f'{heading_number} {title}'
        elif level == 3 and chapter_number >= 0 and subchapter_number > 0 and not _is_unnumbered_markdown_heading(attributes):
            subsubchapter_number += 1
            heading_number = f'{chapter_number}.{subchapter_number}.{subsubchapter_number}'
            if not _title_has_number_prefix(title, heading_number):
                formatted_title = f'{heading_number} {title}'

        rewritten_lines.append(f'{hashes} {formatted_title}{attributes}')
        line_number += 1

        if not _is_learning_objectives_heading(attributes) or chapter_number < 0:
            continue

        learning_objectives_lines = []
        while line_number < len(lines):
            nested_line = lines[line_number]
            if MARKDOWN_HEADING_REGEXP.fullmatch(nested_line):
                break
            learning_objectives_lines.append(nested_line)
            line_number += 1
        rewritten_lines.extend(_rewrite_learning_objectives_block(learning_objectives_lines, chapter_number))

    return '\n'.join(rewritten_lines).rstrip() + '\n'


def _compile_tex_file_to_md(input_path: Path, output_directory: Path) -> Optional[Path]:
    if not _should_compile_tex_file_to_md(input_path):
        return

    # Collect files referenced from the TeX file.
    markdown_texts = []
    for nested_path in _get_flat_references_from_tex_file(input_path, include_sources=False, include_appendices=False):
        if MARKDOWN_REGEXP.search(nested_path.name):
            if BOILERPLATE_MARKDOWN_REGEXP.search(nested_path.name):
                continue
            with nested_path.open('rt') as f:
                markdown_text = f.read()
                markdown_texts.append(markdown_text)
        elif YAML_REGEXP.search(nested_path.name):
            if QUESTIONS_YAML_REGEXP.fullmatch(nested_path.name):
                with nested_path.with_suffix('.md').open('rt') as f:
                    markdown_text = f.read()
                    markdown_texts.append(markdown_text)

    # Convert the collected files to MD.
    markdown_text = '\n\n'.join(markdown_text.strip() for markdown_text in markdown_texts)
    if _is_syllabus(input_path):
        markdown_text = _rewrite_syllabus_markdown(markdown_text)
    markdown_output_name = _get_markdown_output_name(input_path)
    output_path = output_directory / markdown_output_name
    with output_path.open('wt') as f:
        print(markdown_text, file=f)
    return output_path


if TYPE_CHECKING:  # The Protocol class is unavailable in Python <3.8 but that should not prevent us from running the script.
    from typing import Protocol

    class CompilationFunction(Protocol):
        def __call__(self, input_path: Path, *args, **kwargs) -> Union[int, Optional[Path]]: ...


def _compile_fn(args: Tuple['CompilationFunction', Path, Tuple[Any], Dict[Any, Any]]) -> Tuple[Path, Union[int, Optional[Path]]]:
    compile_fn, input_path, args, kwargs = args
    output_path = compile_fn(input_path, *args, *kwargs)
    return input_path, output_path


def _should_compile_tex_file(input_path: Path) -> bool:
    if _should_do_full_compile():
        return True
    if input_path == EXAMPLE_DOCUMENT:
        return True

    changed_paths = set(_changed_paths())
    referenced_paths = set(chain([input_path], _get_flat_references_from_tex_file(input_path)))
    return bool(referenced_paths & changed_paths)


def _ignore_when_copying_root_directory(directory: str, filenames: List[str]) -> List[str]:
    # The PHP packages of PDFToolkit are only used from `ROOT_DIRECTORY`, see `PDFTOOLKIT_DRIVER`.
    if Path(directory).resolve() == PDFTOOLKIT_DIRECTORY.resolve():
        return [filename for filename in filenames if filename == 'vendor']
    return []


def _update_font_database() -> None:
    """
    Generate or update the font names database of LuaLaTeX before documents are compiled in parallel.

    Otherwise, if the database is missing, e.g. in a fresh CI job, each LuaLaTeX process would generate it at the same
    time, which takes minutes.
    """
    _run_command('luaotfload-tool', '--update', timeout=600)


def _compile_tex_files(
    compile_fn: 'CompilationFunction',
    *args,
    input_paths: Optional[Iterable[Path]] = None,
    full_compile: bool = False,
    uses_latex: bool = True,
    should_compile: Optional[Callable[[Path], bool]] = None,
    **kwargs,
) -> None:
    if input_paths is None:
        input_paths = list(_find_files(file_types=['tex']))
        if not full_compile and not _should_do_full_compile():
            removed_indexes = []
            for input_path_index, input_path in enumerate(input_paths):
                if not _should_compile_tex_file(input_path):
                    removed_indexes.append(input_path_index)
                    LOGGER.info('Skipped the compilation of file "%s" because it has not changed in this branch', input_path)
            for removed_index in reversed(removed_indexes):
                del input_paths[removed_index]
    else:
        input_paths = list(input_paths)

    # Skip the files that should not be compiled before preparing the compilation, which takes a while, e.g. to update
    # the font database and to convert EPS and XLSX files, and which is unnecessary if no files remain.
    if should_compile is not None:
        enabled_input_paths = []
        for input_path in input_paths:
            if should_compile(input_path):
                enabled_input_paths.append(input_path)
            else:
                LOGGER.info('Skipped the compilation of file "%s" because it has been disabled', input_path)
        input_paths = enabled_input_paths

    if not input_paths:
        return

    with _replace_variables_for_many_tex_files(input_paths):
        os.environ['TEXINPUTS'] = f'.:{ROOT_COPY_DIRECTORY}/template:'
        try:
            try:
                shutil.rmtree(ROOT_COPY_DIRECTORY)
            except FileNotFoundError:
                pass
            shutil.copytree(ROOT_DIRECTORY, ROOT_COPY_DIRECTORY, ignore=_ignore_when_copying_root_directory)

            _validate_files(file_types=['all'], silent=True)
            if compile_fn in (_compile_tex_file_to_docx, _compile_tex_file_to_md):
                _convert_yaml_questions_to_md(force_overwrite=True)
            elif uses_latex:
                _update_font_database()
            _fixup_line_endings()
            # The PDF files converted from EPS and XLSX files are only inputs of LaTeX.
            if uses_latex:
                _convert_eps_files_to_pdf()
                _convert_xlsx_files_to_pdf()

            compile_parameters = zip(repeat(compile_fn), input_paths, repeat(args), repeat(kwargs))
            some_files_failed = False
            with Pool(None) as pool:
                for input_path, output_path in pool.imap_unordered(_compile_fn, compile_parameters):
                    if isinstance(output_path, int):
                        assert output_path != 0
                        some_files_failed = True
                    elif output_path is None:
                        LOGGER.info('Skipped the compilation of file "%s" because it has been disabled', input_path)
                    else:
                        assert output_path.exists(), f'File "{output_path}" does not exist'
                        LOGGER.info('Compiled file "%s" to "%s"', input_path, output_path)
            if some_files_failed:
                sys.exit(1)
        finally:
            del os.environ['TEXINPUTS']
            try:
                shutil.rmtree(ROOT_COPY_DIRECTORY)
            except FileNotFoundError:
                pass


def _compile_tex_files_to_pdf(previous_continuous: bool, input_paths: Optional[Iterable[Path]], full_compile: bool) -> None:
    _compile_tex_files(_compile_tex_file_to_pdf, previous_continuous, input_paths=input_paths, full_compile=full_compile)


def _compile_tex_files_to_html_pdf(input_paths: Optional[Iterable[Path]], full_compile: bool) -> None:
    _compile_tex_files(
        _compile_tex_file_to_html_pdf, input_paths=input_paths, full_compile=full_compile,
        should_compile=_should_compile_tex_file_to_html_or_epub,
    )


def _compile_tex_files_to_html(
    output_directory: Path,
    input_paths: Optional[Iterable[Path]],
    full_compile: bool,
    from_existing_pdf: bool = False,
) -> None:
    output_directory.mkdir(parents=True, exist_ok=True)
    _compile_tex_files(
        _compile_tex_file_to_html, output_directory, from_existing_pdf, input_paths=input_paths, full_compile=full_compile,
        uses_latex=not from_existing_pdf, should_compile=_should_compile_tex_file_to_html,
    )


def _compile_tex_files_to_epub(
    output_directory: Path,
    input_paths: Optional[Iterable[Path]],
    full_compile: bool,
    from_existing_pdf: bool = False,
) -> None:
    output_directory.mkdir(parents=True, exist_ok=True)
    _compile_tex_files(
        _compile_tex_file_to_epub, output_directory, from_existing_pdf, input_paths=input_paths, full_compile=full_compile,
        uses_latex=not from_existing_pdf, should_compile=_should_compile_tex_file_to_epub,
    )


def _compile_tex_files_to_docx(output_directory: Path, input_paths: Optional[Iterable[Path]], full_compile: bool) -> None:
    output_directory.mkdir(parents=True, exist_ok=True)
    _compile_tex_files(_compile_tex_file_to_docx, output_directory, input_paths=input_paths, full_compile=full_compile)


def _compile_tex_files_to_md(output_directory: Path, input_paths: Optional[Iterable[Path]], full_compile: bool) -> None:
    output_directory.mkdir(parents=True, exist_ok=True)
    _compile_tex_files(_compile_tex_file_to_md, output_directory, input_paths=input_paths, full_compile=full_compile)


def find_files(args: Namespace) -> None:
    file_types = [args.filetype]
    tex_input_paths = [Path(vars(args)['from'])] if vars(args)['from'] is not None else None
    paths = sorted(_find_files(file_types=file_types, tex_input_paths=tex_input_paths))
    for path in paths:
        print(path)


def fixup_languages(args: Namespace) -> None:
    _fixup_languages()


def fixup_line_endings(args: Namespace) -> None:
    _fixup_line_endings()


def validate_files(args: Namespace) -> None:
    _validate_files(file_types=[args.filetype])


def convert_eps_files_to_pdf(args: Namespace) -> None:
    _convert_eps_files_to_pdf()


def convert_xlsx_files_to_pdf(args: Namespace) -> None:
    _convert_xlsx_files_to_pdf()


def convert_md_questions_to_yaml(args: Namespace) -> None:
    _convert_md_questions_to_yaml()


def convert_yaml_questions_to_md(args: Namespace) -> None:
    _convert_yaml_questions_to_md()


def compile_tex_files_to_pdf(args: Namespace) -> None:
    input_paths = sorted(map(Path, args.filenames)) if args.filenames else None
    _compile_tex_files_to_pdf(args.previous_continuous, input_paths, args.full_compile)


def compile_tex_files_to_html_pdf(args: Namespace) -> None:
    input_paths = sorted(map(Path, args.filenames)) if args.filenames else None
    _compile_tex_files_to_html_pdf(input_paths, args.full_compile)


def compile_tex_files_to_html(args: Namespace) -> None:
    input_paths = sorted(map(Path, args.filenames)) if args.filenames else None
    _compile_tex_files_to_html(Path(args.outputdir), input_paths, args.full_compile, args.from_existing_pdf)


def compile_tex_files_to_epub(args: Namespace) -> None:
    input_paths = sorted(map(Path, args.filenames)) if args.filenames else None
    _compile_tex_files_to_epub(Path(args.outputdir), input_paths, args.full_compile, args.from_existing_pdf)


def compile_tex_files_to_docx(args: Namespace) -> None:
    input_paths = sorted(map(Path, args.filenames)) if args.filenames else None
    _compile_tex_files_to_docx(Path(args.outputdir), input_paths, args.full_compile)


def compile_tex_files_to_md(args: Namespace) -> None:
    input_paths = sorted(map(Path, args.filenames)) if args.filenames else None
    _compile_tex_files_to_md(Path(args.outputdir), input_paths, args.full_compile)


def main():
    parser = ArgumentParser(
        prog='template.py',
        description='Process ISTQB documents written with the LaTeX+Markdown template',
        epilog='This program requires that Git, LibreOffice, Pandoc, PHP, Poppler, and TeX Live are installed.',
    )
    subparsers = parser.add_subparsers()

    parser_find_files = subparsers.add_parser(
        'find-files',
        help='Produce a newline-separated list of different types of files in this repository',
    )
    parser_find_files.add_argument('filetype', choices=FILETYPES)
    parser_find_files.add_argument('-f', '--from', help='a TeX document in which the files should be used')
    parser_find_files.set_defaults(func=find_files)

    parser_fixup_languages = subparsers.add_parser(
        'fixup-languages',
        help='Determine and add `babel-language` to language definitions if missing',
    )
    parser_fixup_languages.set_defaults(func=fixup_languages)

    parser_fixup_line_endings = subparsers.add_parser(
        'fixup-line-endings',
        help='Convert all text files to Unix-style line endings',
    )
    parser_fixup_line_endings.set_defaults(func=fixup_line_endings)

    parser_validate_files = subparsers.add_parser(
        'validate-files',
        help='Validate the different types of files in this repository',
    )
    parser_validate_files.add_argument('filetype', choices=VALIDATABLE_FILETYPES)
    parser_validate_files.set_defaults(func=validate_files)

    parser_convert_eps_files_to_pdf = subparsers.add_parser(
        'convert-eps-to-pdf',
        help='Convert all EPS files in this repository to PDF',
    )
    parser_convert_eps_files_to_pdf.set_defaults(func=convert_eps_files_to_pdf)

    parser_convert_xlsx_files_to_pdf = subparsers.add_parser(
        'convert-xlsx-to-pdf',
        help='Convert all XLSX files in this repository to PDF',
    )
    parser_convert_xlsx_files_to_pdf.set_defaults(func=convert_xlsx_files_to_pdf)

    parser_convert_md_questions_to_yaml = subparsers.add_parser(
        'convert-md-questions-to-yaml',
        help='Convert all MD files with questions definitions to YAML',
    )
    parser_convert_md_questions_to_yaml.set_defaults(func=convert_md_questions_to_yaml)

    parser_convert_yaml_questions_to_md = subparsers.add_parser(
        'convert-yaml-questions-to-md',
        help='Convert all YAML files with questions definitions to MD',
    )
    parser_convert_yaml_questions_to_md.set_defaults(func=convert_yaml_questions_to_md)

    parser_compile_tex_to_pdf = subparsers.add_parser(
        'compile-tex-to-pdf',
        help='Compile all TeX files in this repository to PDF',
    )
    parser_compile_tex_to_pdf.add_argument(
        '-pvc', '--previous-continuous',
        action='store_true',
        help='Keep recompiling the TeX files as they change',
    )
    parser_compile_tex_to_pdf.add_argument(
        '--full-compile',
        action='store_true',
        help='Compile all TeX files, including files that have not changed in this branch',
    )
    parser_compile_tex_to_pdf.add_argument('filenames', nargs='*')
    parser_compile_tex_to_pdf.set_defaults(func=compile_tex_files_to_pdf)

    parser_compile_tex_to_html_pdf = subparsers.add_parser(
        'compile-tex-to-html-pdf',
        help='Compile all TeX files in this repository that should be compiled to HTML or EPUB to PDF in HTML mode',
    )
    parser_compile_tex_to_html_pdf.add_argument(
        '--full-compile',
        action='store_true',
        help='Compile all TeX files, including files that have not changed in this branch',
    )
    parser_compile_tex_to_html_pdf.add_argument('filenames', nargs='*')
    parser_compile_tex_to_html_pdf.set_defaults(func=compile_tex_files_to_html_pdf)

    parser_compile_tex_to_html = subparsers.add_parser(
        'compile-tex-to-html',
        help='Compile all TeX files in this repository to HTML',
    )
    parser_compile_tex_to_html.add_argument(
        '--full-compile',
        action='store_true',
        help='Compile all TeX files, including files that have not changed in this branch',
    )
    parser_compile_tex_to_html.add_argument(
        '--from-existing-pdf',
        action='store_true',
        help='Derive HTML from the PDF files that the command compile-tex-to-html-pdf produced rather than compile them',
    )
    parser_compile_tex_to_html.add_argument('outputdir')
    parser_compile_tex_to_html.add_argument('filenames', nargs='*')
    parser_compile_tex_to_html.set_defaults(func=compile_tex_files_to_html)

    parser_compile_tex_to_epub = subparsers.add_parser(
        'compile-tex-to-epub',
        help='Compile all TeX files in this repository to EPUB',
    )
    parser_compile_tex_to_epub.add_argument(
        '--full-compile',
        action='store_true',
        help='Compile all TeX files, including files that have not changed in this branch',
    )
    parser_compile_tex_to_epub.add_argument(
        '--from-existing-pdf',
        action='store_true',
        help='Derive EPUB from the PDF files that the command compile-tex-to-html-pdf produced rather than compile them',
    )
    parser_compile_tex_to_epub.add_argument('outputdir')
    parser_compile_tex_to_epub.add_argument('filenames', nargs='*')
    parser_compile_tex_to_epub.set_defaults(func=compile_tex_files_to_epub)

    parser_compile_tex_files_to_docx = subparsers.add_parser(
        'compile-tex-to-docx',
        help='Compile all TeX files in this repository to DOCX',
    )
    parser_compile_tex_files_to_docx.add_argument(
        '--full-compile',
        action='store_true',
        help='Compile all TeX files, including files that have not changed in this branch',
    )
    parser_compile_tex_files_to_docx.add_argument('outputdir')
    parser_compile_tex_files_to_docx.add_argument('filenames', nargs='*')
    parser_compile_tex_files_to_docx.set_defaults(func=compile_tex_files_to_docx)

    parser_compile_tex_files_to_md = subparsers.add_parser(
        'compile-tex-to-md',
        help='Compile selected TeX files in this repository to a combined MD file',
    )
    parser_compile_tex_files_to_md.add_argument(
        '--full-compile',
        action='store_true',
        help='Compile all TeX files, including files that have not changed in this branch',
    )
    parser_compile_tex_files_to_md.add_argument('outputdir')
    parser_compile_tex_files_to_md.add_argument('filenames', nargs='*')
    parser_compile_tex_files_to_md.set_defaults(func=compile_tex_files_to_md)

    args = parser.parse_args()
    if 'func' not in args:
        parser.print_help()
    else:
        args.func(args)


if __name__ == '__main__':
    logging.basicConfig(level=logging.INFO, format='%(asctime)s\t[%(levelname)s]\t%(message)s')
    main()
