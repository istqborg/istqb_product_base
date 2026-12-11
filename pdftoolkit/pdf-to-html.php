<?php

/*
 * Derive semantic HTML from a tagged PDF document with PDFToolkit.
 *
 * Usage: php pdf-to-html.php INPUT.pdf OUTPUT.html [OUTPUT.css]
 *
 * - OUTPUT.html is a single self-contained HTML file: figures are rendered with Poppler and embedded as `data:` URIs.
 * - OUTPUT.css, if given, receives the stylesheets that LaTeX attached to the PDF (latex-lab's CSS for lists and for
 *   the alignment of MathML), so that other formats such as EPUB can use them without the rest of PDFToolkit's CSS.
 * - A JSON report with PDFToolkit's diagnostics is printed to the standard output.
 *
 * Exit codes: 0 on success, 1 on failure, and 2 if PDFToolkit reported a diagnostic that is not listed in
 * EXPECTED_DIAGNOSTICS below. In the last case, the outputs are still written, so that they can be inspected.
 *
 * This is the only file that uses the API of PDFToolkit, so that a change of the API or of the converter stays local.
 * See also <https://github.com/istqborg/istqb_product_base/issues/152>.
 */

declare(strict_types=1);

require __DIR__ . '/vendor/autoload.php';

use PDF\Html\DerivationLimits;
use PDF\Html\DerivationPolicy;
use PDF\Html\HtmlDeriver;
use PDF\Html\Model\ImageContent;
use PDF\Html\PdfToHtml;
use PDF\Html\Reading\ReadingLimits;
use PDF\Html\Reading\ReadPdfSource;
use PDF\Html\Rendering\GraphicsRasterizer;
use PDF\Html\Rendering\RasterContentRenderer;
use PDF\Html\Rendering\RenderingDocument;
use PDF\Reading\DocumentReader;
use PDF\Reading\FileBytes;
use PDF\Reading\ImageCodecs\PhpDecoder;
use PDF\Reading\ReaderLimits;

/** Diagnostics that PDFToolkit reports for our documents and that don't indicate a loss of content. */
const EXPECTED_DIAGNOSTICS = [
    // The PDF documents contain no JavaScript; PDFToolkit notes that its safe profile would not derive any.
    'scripts-disabled',
    // hyperref's `/OpenAction` is a `GoTo` action, which PDFToolkit doesn't translate to HTML.
    'source-interpretation',
    // PDFToolkit lays out list labels and bodies with low-specificity CSS.
    'list-block-layout',
    // A page has no content of its own, e.g. an empty page before a chapter.
    'page-content-identifier',
    // We merge all of latex-lab's HTML supplements, see `mergeCatalogHtmlSupplements` below.
    'catalog-html-supplements-merged',
    // The safe output policy omits some declarations of latex-lab's CSS, such as `border`.
    'blocked-css',
];

/** The resolution of rendered figures: 300 dpi, the usual resolution of print. */
const RESOLUTION_DPI = 300;

/**
 * PDFToolkit's default limits guard against untrusted input, and they are too low for long documents: the example
 * document, with 39 pages, uses 64 % of the default budget of source nodes, so a syllabus of about 60 pages fails with
 * "The cumulative source nodes budget was exceeded." Our PDF documents come from our own build, so we multiply the
 * limits that grow with the length of a document by LIMIT_FACTOR, which leaves room for about 1,200 pages. Limits
 * that don't grow with the length, such as the nesting depth and the size of a single stream, keep their defaults.
 */
const LIMIT_FACTOR = 20;

/** Return the limits of the PDF reader, of reading the tagged PDF, and of deriving HTML for our documents. */
function limits(): array
{
    $reader = new ReaderLimits();
    $reading = new ReadingLimits();
    $derivation = new DerivationLimits();
    return [
        new ReaderLimits(
            maxFileBytes: LIMIT_FACTOR * $reader->maxFileBytes,
            maxContainerEntries: LIMIT_FACTOR * $reader->maxContainerEntries,
            maxObjects: LIMIT_FACTOR * $reader->maxObjects,
            maxCrossReferenceEntries: LIMIT_FACTOR * $reader->maxCrossReferenceEntries,
            maxTotalDecodedBytes: LIMIT_FACTOR * $reader->maxTotalDecodedBytes,
            maxParsedValues: LIMIT_FACTOR * $reader->maxParsedValues,
            maxRetainedBytes: LIMIT_FACTOR * $reader->maxRetainedBytes,
        ),
        new ReadingLimits(
            maximumNodes: LIMIT_FACTOR * $reading->maximumNodes,
            maximumInstructions: LIMIT_FACTOR * $reading->maximumInstructions,
            maximumContentBytes: LIMIT_FACTOR * $reading->maximumContentBytes,
            maximumTextBytes: LIMIT_FACTOR * $reading->maximumTextBytes,
            maximumMappings: LIMIT_FACTOR * $reading->maximumMappings,
            maximumAssetsBytes: LIMIT_FACTOR * $reading->maximumAssetsBytes,
        ),
        new DerivationLimits(
            maximumNodes: LIMIT_FACTOR * $derivation->maximumNodes,
            maximumOutputBytes: LIMIT_FACTOR * $derivation->maximumOutputBytes,
            maximumAssetBytes: LIMIT_FACTOR * $derivation->maximumAssetBytes,
        ),
    ];
}

/** Renders figures with Poppler's `pdftocairo`, which is part of poppler-utils. */
final class PopplerRasterizer implements GraphicsRasterizer
{
    public function rasterize(RenderingDocument $document): ImageContent
    {
        $directory = sys_get_temp_dir() . '/pdf-to-html-' . bin2hex(random_bytes(8));
        if (!mkdir($directory, 0700)) {
            throw new RuntimeException("Can't create the temporary directory $directory.");
        }
        try {
            $input = $directory . '/figure.pdf';
            if (file_put_contents($input, $document->bytes) === false) {
                throw new RuntimeException("Can't write the figure to $input.");
            }
            $command = ['pdftocairo', '-png', '-singlefile', '-r', (string) RESOLUTION_DPI, $input, $directory . '/figure'];
            $process = proc_open($command, [1 => ['pipe', 'w'], 2 => ['pipe', 'w']], $pipes);
            if ($process === false) {
                throw new RuntimeException("Can't run pdftocairo; is poppler-utils installed?");
            }
            $stdout = stream_get_contents($pipes[1]);
            $stderr = stream_get_contents($pipes[2]);
            fclose($pipes[1]);
            fclose($pipes[2]);
            $status = proc_close($process);
            if ($status !== 0) {
                throw new RuntimeException("pdftocairo failed with exit code $status: $stdout$stderr");
            }
            $png = file_get_contents($directory . '/figure.png');
            if ($png === false) {
                throw new RuntimeException("pdftocairo produced no image.");
            }
            return new ImageContent($png, 'image/png', $document->widthPoints, $document->heightPoints, $document->sourcePage);
        } finally {
            foreach (glob($directory . '/*') ?: [] as $file) {
                unlink($file);
            }
            rmdir($directory);
        }
    }
}

/** Return the contents of the `<style>` elements in the head of an HTML document, in document order. */
function head_stylesheets(string $html): array
{
    $document = Dom\HTMLDocument::createFromString($html, LIBXML_NOERROR);
    $stylesheets = [];
    foreach ($document->head?->getElementsByTagName('style') ?? [] as $style) {
        $stylesheets[] = $style->textContent;
    }
    return $stylesheets;
}

function main(array $arguments): int
{
    if (count($arguments) < 3 || count($arguments) > 4) {
        fwrite(STDERR, "Usage: php pdf-to-html.php INPUT.pdf OUTPUT.html [OUTPUT.css]\n");
        return 1;
    }
    [, $input, $output] = $arguments;
    $cssOutput = $arguments[3] ?? null;
    $start = microtime(true);

    [$readerLimits, $readingLimits, $derivationLimits] = limits();
    $maximumBytes = $readerLimits->maxFileBytes;
    $bytes = is_file($input) ? file_get_contents($input, false, null, 0, $maximumBytes + 1) : false;
    if ($bytes === false) {
        throw new RuntimeException("Can't read the PDF document $input.");
    }
    if (strlen($bytes) > $maximumBytes) {
        throw new RuntimeException("The PDF document $input exceeds PDFToolkit's limit of $maximumBytes bytes.");
    }

    $policy = new DerivationPolicy(
        // Render each figure as a whole from its structure `BBox`. In the default semantic profile, images with a soft
        // mask (e.g. PNG files with an alpha channel) are rendered as a whole page, see
        // <https://github.com/PDFToolkit/pdf-to-html/issues/4>.
        preferVisualFigures: true,
        // The PDF documents are produced by our own build, so we keep the stylesheets that latex-lab attaches to them:
        // CSS for lists and for the alignment of MathML.
        allowEmbeddedStylesheets: true,
        mergeCatalogHtmlSupplements: true,
    );
    $converter = new PdfToHtml(
        // Decode JPEG, JPEG 2000, and JBIG2 images in PHP; no native codecs are required.
        reader: new DocumentReader(limits: $readerLimits, imageDecoder: new PhpDecoder()),
        source: new ReadPdfSource(limits: $readingLimits, policy: $policy, derivationLimits: $derivationLimits),
        deriver: new HtmlDeriver(
            policy: $policy,
            limits: $derivationLimits,
            renderer: new RasterContentRenderer(new PopplerRasterizer()),
        ),
    );
    $result = $converter->convert(new FileBytes($bytes), basename($input));

    if (file_put_contents($output, $result->html) === false) {
        throw new RuntimeException("Can't write the HTML document $output.");
    }
    // Write the assets that the HTML document refers to by name rather than as `data:` URIs, if any.
    $writtenAssets = [];
    foreach ($result->assets as $asset) {
        if (str_contains($result->html, '"' . $asset->filename . '"')) {
            $path = dirname($output) . '/' . $asset->filename;
            if (file_put_contents($path, $asset->bytes) === false) {
                throw new RuntimeException("Can't write the asset $path.");
            }
            $writtenAssets[] = $asset->filename;
        }
    }
    if ($cssOutput !== null) {
        // PDFToolkit writes its own stylesheet first and appends the HTML supplements from the PDF after it.
        $supplements = array_slice(head_stylesheets($result->html), 1);
        if (file_put_contents($cssOutput, implode("\n", $supplements) . "\n") === false) {
            throw new RuntimeException("Can't write the stylesheet $cssOutput.");
        }
    }

    $diagnostics = array_map(static fn ($diagnostic): array => [
        'code' => $diagnostic->code,
        'message' => $diagnostic->message,
        'source' => $diagnostic->source,
        'expected' => in_array($diagnostic->code, EXPECTED_DIAGNOSTICS, true),
    ], $result->diagnostics);
    $unexpected = array_values(array_filter($diagnostics, static fn (array $diagnostic): bool => !$diagnostic['expected']));
    echo json_encode([
        'input' => $input,
        'html' => $output,
        'css' => $cssOutput,
        'assets' => $writtenAssets,
        'seconds' => round(microtime(true) - $start, 1),
        'diagnostics' => $diagnostics,
        'unexpectedDiagnostics' => count($unexpected),
    ], JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_PRETTY_PRINT) . "\n";
    foreach ($unexpected as $diagnostic) {
        fwrite(STDERR, "Unexpected PDFToolkit diagnostic {$diagnostic['code']}: {$diagnostic['message']}\n");
    }
    return $unexpected === [] ? 0 : 2;
}

try {
    exit(main($argv));
} catch (Throwable $exception) {
    fwrite(STDERR, get_class($exception) . ': ' . $exception->getMessage() . "\n");
    exit(1);
}
