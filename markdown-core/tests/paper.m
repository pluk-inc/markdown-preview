// Tests of paper (print and export) and of the caret through the C API of the core, with no
// window and no GPU: a renderer with no surface (mdcore_create(NULL)) lays
// out a full document for a page height. One additional test uses an
// offscreen layer when Metal is available to check picture replacement.
//
//   mdcore-paper-tests <samples folder>
//
// test.sh builds and runs it. It prints one line for each failure and
// exits with 1 when one failed.
#import <Foundation/Foundation.h>
#import <CoreText/CoreText.h>
#import <PDFKit/PDFKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#include "mdcore.h"

static int failures = 0;

#define EXPECT(condition, ...)                                              \
    do {                                                                    \
        if (!(condition)) {                                                 \
            failures += 1;                                                  \
            fprintf(stderr, "%s:%d: ", __FILE__, __LINE__);                 \
            fprintf(stderr, __VA_ARGS__);                                   \
            fprintf(stderr, "\n");                                          \
        }                                                                   \
    } while (0)

// The printable area of a Letter page with the margins of the print style
// of the app (54 pt at the sides, 36 at the top, 43.2 at the bottom).
static const double PAPER_WIDTH = 612 - 2 * 54, PAPER_HEIGHT = 792 - 36 - 43.2;

static bool on_screen;

static void *paper_renderer(const char *markdown, double body_size) {
    void *ctx = mdcore_create(NULL);
    CTFontRef body = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, body_size, NULL);
    CTFontRef bold = CTFontCreateCopyWithSymbolicTraits(body, body_size, NULL, kCTFontTraitBold, kCTFontTraitBold);
    CTFontRef mono = CTFontCreateUIFontForLanguage(kCTFontUIFontUserFixedPitch, body_size, NULL);
    mdcore_style style = {
        .body_font = body, .bold_font = bold, .heading_font = bold, .code_font = mono,
        .body_size = body_size, .line_height = 1.6,
        .text = {0, 0, 0, 255}, .secondary = {100, 100, 100, 255}, .link = {0, 0, 200, 255}, .code_border = {0, 0, 0, 255},
        .paper = PAPER_HEIGHT, .paper_scrolls = on_screen,
    };
    mdcore_set_style(ctx, &style);
    CFRelease(body);
    CFRelease(bold);
    CFRelease(mono);
    mdcore_set_markdown(ctx, markdown, (long)strlen(markdown));
    mdcore_resize(ctx, PAPER_WIDTH, PAPER_HEIGHT, 1);
    return ctx;
}

// Lays out all of the document. Each picture that the core asks for gets
// the size `width` by `height` (or none, for a size of 0). The count of
// the passes: one more than the rounds of answers.
static int lay_out(void *ctx, double width, double height) {
    int passes = 0;
    while (passes < 10) {
        passes += 1;
        if (mdcore_paper_lay_out(ctx)) {
            return passes;
        }
        long length, pixel_width, pixel_height;
        const char *address;
        while ((address = mdcore_image_wanted(ctx, &length, &pixel_width, &pixel_height))) {
            NSString *copy = [[NSString alloc] initWithBytes:address length:length encoding:NSUTF8StringEncoding];
            mdcore_image_size size = {copy.UTF8String, length, width, height, (long)width};
            mdcore_set_image_sizes(ctx, &size, 1);
        }
    }
    return passes;
}

// A renderer with no surface lays out all of the full sample, and the
// page has its real height: a second lay out changes nothing. A draw
// does nothing, and the calls that give pixels too.
static void test_full_sample(NSString *samples) {
    NSString *path = [samples stringByAppendingPathComponent:@"full.md"];
    NSString *markdown = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    EXPECT(markdown != nil, "no %s", path.UTF8String);
    void *ctx = paper_renderer(markdown.UTF8String, 12);
    int passes = lay_out(ctx, 0, 0);
    EXPECT(passes < 10, "the pictures never settled");
    double top, height;
    long revision = mdcore_page_area(ctx, &top, &height);
    EXPECT(top == 0, "the page starts at %f", top);
    EXPECT(height > PAPER_HEIGHT * 3, "the full sample is %f points high", height);
    EXPECT(mdcore_paper_lay_out(ctx), "a second lay out waits");
    double top2, height2;
    EXPECT(mdcore_page_area(ctx, &top2, &height2) == revision, "a second lay out changed the page");
    EXPECT(height2 == height, "the height changed: %f, %f", height, height2);
    // Pages of paper: in order down the page, each no higher than the
    // paper, from the top of the page.
    long count = mdcore_paper_pages(ctx);
    EXPECT(count > 3, "%ld pages", count);
    double last = top;
    for (long page = 0; page < count; page++) {
        double page_top, page_height;
        EXPECT(mdcore_paper_page(ctx, page, &page_top, &page_height), "no page %ld", page);
        EXPECT(page == 0 ? page_top == top : page_top >= last, "page %ld at %f, after %f", page, page_top, last);
        EXPECT(page_height > 0 && page_height <= PAPER_HEIGHT + 1e-6, "page %ld is %f high", page, page_height);
        last = page_top + page_height;
    }
    EXPECT(last <= top + height, "the pages end at %f, below the page", last);
    double unused;
    EXPECT(!mdcore_paper_page(ctx, count, &unused, &unused), "a page after the last");
    // No surface: these do nothing and do not crash.
    mdcore_draw(ctx, 0);
    EXPECT(!mdcore_draw_figures(ctx), "a renderer with no surface drew figures");
    uint8_t pixel[4] = {0};
    mdcore_set_image_pixels(ctx, "x.png", 5, pixel, 1, 1, 4);
    mdcore_destroy(ctx);
}

// A picture waits for its size: the lay out says so until the host gives
// one, and then the page is higher by the picture, which is no higher
// than a page.
static void test_pictures_settle(void) {
    void *ctx = paper_renderer("Before\n\n![tall](tall.png)\n\nAfter\n", 12);
    EXPECT(!mdcore_paper_lay_out(ctx), "the picture did not wait");
    double top, before;
    mdcore_page_area(ctx, &top, &before);
    int passes = lay_out(ctx, 300, 3000);
    // The first pass still waits; the second one has the size.
    EXPECT(passes == 2, "%d passes", passes);
    double after;
    mdcore_page_area(ctx, &top, &after);
    EXPECT(after > before + PAPER_HEIGHT / 2, "the page did not grow: %f, %f", before, after);
    EXPECT(after < before + PAPER_HEIGHT + 100, "the picture is higher than a page: %f, %f", before, after);

    mdcore_set_markdown(ctx, "", 0);
    long length;
    const char *removed = mdcore_image_removed(ctx, &length);
    EXPECT(removed && length == 8 && !memcmp(removed, "tall.png", 8), "missing removed image");
    EXPECT(!mdcore_image_removed(ctx, &length), "duplicate removal");
    const char source[] = "![](tall.png)";
    mdcore_set_markdown(ctx, source, sizeof(source) - 1);
    EXPECT(!mdcore_paper_lay_out(ctx), "reinserted image reused the old size");
    mdcore_destroy(ctx);
}

static void test_same_size_replacement(void) {
    if (!MTLCreateSystemDefaultDevice()) {
        fprintf(stderr, "Skipping picture replacement (no Metal device)\n");
        return;
    }
    __attribute__((objc_precise_lifetime)) CAMetalLayer *layer = [CAMetalLayer layer];
    void *ctx = mdcore_create((__bridge void *)layer);
    const char source[] = "![](x.png)";
    mdcore_set_markdown(ctx, source, sizeof(source) - 1);
    mdcore_resize(ctx, 320, 240, 1);
    @autoreleasepool { mdcore_draw(ctx, 0); }
    long length, w, h;
    EXPECT(mdcore_image_wanted(ctx, &length, &w, &h) && !w && !h, "expected a size request");
    mdcore_image_size size = {"x.png", 5, 16, 16, 16};
    uint32_t pixels[16 * 16] = {0};
    mdcore_set_image_pixels(ctx, "x.png", 5, pixels, 16, 16, 16 * 4);
    for (int pass = 0; pass < 2; pass++) {
        mdcore_set_image_sizes(ctx, &size, 1);
        @autoreleasepool { mdcore_draw(ctx, 0); }
        const char *name = mdcore_image_wanted(ctx, &length, &w, &h);
        EXPECT(name && length == 5 && !memcmp(name, "x.png", 5) && w == 16 && h == 16,
               "missing pixel request on pass %d", pass);
        for (int i = 0; i < 16 * 16; i++) pixels[i] = pass ? 0xff0000ff : 0xffff0000;
        mdcore_set_image_pixels(ctx, "x.png", 5, pixels, 16, 16, 16 * 4);
        @autoreleasepool { mdcore_draw(ctx, 0); }
        EXPECT(mdcore_image_shown(ctx, "x.png", 5, &w, &h) && !mdcore_wants_images(ctx),
               "picture did not settle on pass %d", pass);
    }
    mdcore_destroy(ctx);
}

// The pages of a renderer as a PDF in memory, a page of US Letter for
// each page of the core, with the margins of the print style.
static PDFDocument *paper_pdf(void *ctx, NSData **bytes) {
    long count = mdcore_paper_pages(ctx);
    NSMutableData *data = [NSMutableData data];
    CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData((__bridge CFMutableDataRef)data);
    CGRect paper = CGRectMake(0, 0, 612, 792);
    CGContextRef pdf = CGPDFContextCreate(consumer, &paper, NULL);
    for (long page = 0; page < count; page++) {
        CGPDFContextBeginPage(pdf, NULL);
        CGContextSaveGState(pdf);
        // The top left of the printable area, with y down.
        CGContextTranslateCTM(pdf, 54, 792 - 36);
        CGContextScaleCTM(pdf, 1, -1);
        mdcore_paper_draw(ctx, page, pdf);
        CGContextRestoreGState(pdf);
        CGPDFContextEndPage(pdf);
    }
    CGPDFContextClose(pdf);
    CGContextRelease(pdf);
    CGDataConsumerRelease(consumer);
    PDFDocument *doc = [[PDFDocument alloc] initWithData:data];
    EXPECT(doc.pageCount == (NSUInteger)count, "%ld pages in the PDF, %ld in the core", (long)doc.pageCount, count);
    if (bytes) {
        *bytes = data;
    }
    return doc;
}

static long ink_top(PDFPage *page) {
    enum { WIDTH = 612, HEIGHT = 792 };
    NSMutableData *pixels = [NSMutableData dataWithLength:WIDTH * HEIGHT];
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef bitmap = CGBitmapContextCreate(pixels.mutableBytes, WIDTH, HEIGHT, 8, WIDTH, gray, (CGBitmapInfo)kCGImageAlphaNone);
    CGColorSpaceRelease(gray);
    CGContextSetGrayFillColor(bitmap, 1, 1);
    CGContextFillRect(bitmap, CGRectMake(0, 0, WIDTH, HEIGHT));
    [page drawWithBox:kPDFDisplayBoxMediaBox toContext:bitmap];
    CGContextRelease(bitmap);
    const uint8_t *bytes = pixels.bytes;
    for (long at = 0; at < WIDTH * HEIGHT; at++) {
        if (bytes[at] < 200) {
            return at / WIDTH;
        }
    }
    return HEIGHT;
}

// The full sample as a PDF: the pages have the size of the paper, and
// PDFKit finds the text of the document in them, inside the margins (at
// the top, the ink: its box of a formula is taller than the formula).
static void test_full_sample_pdf(NSString *samples) {
    NSString *path = [samples stringByAppendingPathComponent:@"full.md"];
    NSString *markdown = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    void *ctx = paper_renderer(markdown.UTF8String, 12);
    lay_out(ctx, 0, 0);
    NSData *data;
    PDFDocument *doc = paper_pdf(ctx, &data);
    NSMutableString *all = [NSMutableString string];
    for (NSUInteger i = 0; i < doc.pageCount; i++) {
        PDFPage *page = [doc pageAtIndex:i];
        NSRect box = [page boundsForBox:kPDFDisplayBoxMediaBox];
        EXPECT(box.size.width == 612 && box.size.height == 792, "page %lu is %s", (unsigned long)i, NSStringFromRect(box).UTF8String);
        NSString *string = page.string ?: @"";
        [all appendString:string];
        [all appendString:@" "];
        // The text, and at the top the ink, is inside the margins.
        if (string.length > 0) {
            NSRect used = [[page selectionForRange:NSMakeRange(0, string.length)] boundsForPage:page];
            EXPECT(NSMinX(used) >= 54 - 1 && NSMaxX(used) <= 612 - 54 + 1, "page %lu: text from x %f to %f", (unsigned long)i, NSMinX(used), NSMaxX(used));
            EXPECT(NSMinY(used) >= 43.2 - 1, "page %lu: text down to y %f", (unsigned long)i, NSMinY(used));
            EXPECT(ink_top(page) >= 36 - 1, "page %lu: ink from %ld points below the top", (unsigned long)i, ink_top(page));
        }
    }
    // Each word of the text of the document is in the PDF. PDFKit gives
    // a ligature as one character.
    NSDictionary *ligatures = @{@"ﬀ": @"ff", @"ﬁ": @"fi", @"ﬂ": @"fl", @"ﬃ": @"ffi", @"ﬄ": @"ffl"};
    for (NSString *ligature in ligatures) {
        [all replaceOccurrencesOfString:ligature withString:ligatures[ligature] options:0 range:NSMakeRange(0, all.length)];
    }
    mdcore_select_all(ctx);
    long length;
    const char *bytes = mdcore_selection_text(ctx, &length);
    NSString *text = [[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding];
    // Words and numbers: a row of a table can have only numbers.
    NSCharacterSet *notWordCharacters = NSCharacterSet.alphanumericCharacterSet.invertedSet;
    // Not the words of formulas (their LaTeX) and of the alternative text
    // of images: the page shows a formula and a picture. Counted: the
    // same word in the text around them is still on the page.
    NSCountedSet *hidden = [NSCountedSet set];
    NSRegularExpression *shown = [NSRegularExpression regularExpressionWithPattern:@"\\$\\$[\\s\\S]*?\\$\\$|\\$[^$\\n]+\\$|```math[\\s\\S]*?```|!\\[[^\\]]*\\]" options:0 error:nil];
    for (NSTextCheckingResult *match in [shown matchesInString:markdown options:0 range:NSMakeRange(0, markdown.length)]) {
        [hidden addObjectsFromArray:[[markdown substringWithRange:match.range] componentsSeparatedByCharactersInSet:notWordCharacters]];
    }
    // Whole words: "image" is not found in "images".
    NSSet *printed = [NSSet setWithArray:[all componentsSeparatedByCharactersInSet:notWordCharacters]];
    NSCountedSet *words = [[NSCountedSet alloc] initWithArray:[text componentsSeparatedByCharactersInSet:notWordCharacters]];
    int missing = 0;
    for (NSString *word in words) {
        if (word.length >= 3 && [words countForObject:word] > [hidden countForObject:word] && ![printed containsObject:word]) {
            missing += 1;
            if (missing <= 20) {
                fprintf(stderr, "  not in the PDF: %s\n", word.UTF8String);
            }
        }
    }
    EXPECT(missing == 0, "%d words of the document are not in the PDF", missing);
    if (getenv("MDCORE_PAPER_PDF")) {
        NSError *error;
        BOOL written = [data writeToFile:@(getenv("MDCORE_PAPER_PDF")) options:NSDataWritingAtomic error:&error];
        EXPECT(written, "the PDF is not at %s: %s", getenv("MDCORE_PAPER_PDF"), error.localizedDescription.UTF8String);
    }
    mdcore_destroy(ctx);
}

// A diagram is drawn as lines and text, and the text after it is drawn
// too: the drawing of a figure once freed the steps of the rest of the
// page.
static void test_text_after_diagram(void) {
    void *ctx = paper_renderer("```mermaid\ngraph LR\n    A[Start] --> B[Done]\n```\n\nThe text after the diagram.\n", 12);
    lay_out(ctx, 0, 0);
    PDFDocument *doc = paper_pdf(ctx, NULL);
    NSString *string = [doc pageAtIndex:0].string ?: @"";
    EXPECT([string containsString:@"Start"] && [string containsString:@"Done"], "the diagram's text is not in the PDF: %s", string.UTF8String);
    EXPECT([string containsString:@"The text after the diagram."], "the text after the diagram is not in the PDF: %s", string.UTF8String);
    mdcore_destroy(ctx);
}

// What a book (EPUB) reads of a document: the styles of a text, the
// alignment of the columns of a table.
static void test_book_text(void) {
    void *ctx = paper_renderer("Plain **bold** *italic* `code` ~~gone~~ [**linked**](https://example.com) $x$ <u>under</u> <mark>marked</mark> <kbd>key</kbd> end\n\n| a | b | c |\n|:-:|--:|---|\n| 1 | 2 | 3 |\n\nPics <img src=\"a.png\" alt=\"A\" width=\"128\"> <img src=\"b.png\" width=\"50%\"> end\n", 12);
    lay_out(ctx, 0, 0);
    mdcore_run runs[32];
    long count = mdcore_block_runs(ctx, 0, 0, runs, 32);
    long length = 0;
    const char *text = mdcore_block_text(ctx, 0, 0, &length);
    NSString *string = [[NSString alloc] initWithBytes:text length:length encoding:NSUTF8StringEncoding];
    int seen = 0;
    long end = 0;
    for (long i = 0; i < count && i < 32; i++) {
        EXPECT(runs[i].from == end, "run %ld starts at %ld, not at the end of the one before (%ld)", i, runs[i].from, end);
        end = runs[i].to;
        NSString *part = [[NSString alloc] initWithBytes:text + runs[i].from length:runs[i].to - runs[i].from encoding:NSUTF8StringEncoding];
        if ([part isEqualToString:@"bold"]) { EXPECT(runs[i].style == 1, "bold has the style %d", runs[i].style); seen |= 1; }
        if ([part isEqualToString:@"italic"]) { EXPECT(runs[i].style == 2, "italic has the style %d", runs[i].style); seen |= 2; }
        if ([part isEqualToString:@"code"]) { EXPECT(runs[i].style == 4, "code has the style %d", runs[i].style); seen |= 4; }
        if ([part isEqualToString:@"gone"]) { EXPECT(runs[i].style == 8, "struck text has the style %d", runs[i].style); seen |= 8; }
        if ([part isEqualToString:@"linked"]) { EXPECT(runs[i].style == (1 | 16), "bold text of a link has the style %d", runs[i].style); seen |= 16; }
        if ([part isEqualToString:@"\uFFFC"]) { EXPECT(runs[i].style == 64, "a formula has the style %d", runs[i].style); seen |= 64; }
        if ([part isEqualToString:@"under"]) { EXPECT(runs[i].style == 128, "underlined text has the style %d", runs[i].style); seen |= 128; }
        if ([part isEqualToString:@"marked"]) { EXPECT(runs[i].style == 256, "highlighted text has the style %d", runs[i].style); seen |= 256; }
        if ([part isEqualToString:@"key"]) { EXPECT(runs[i].style == (2048 | 4), "a key has the style %d", runs[i].style); seen |= 2048; }
    }
    EXPECT(end == length, "the runs end at %ld, the text at %ld", end, length);
    EXPECT(seen == (15 | 16 | 64 | 128 | 256 | 2048), "not each style has a run of its own in \"%s\"", string.UTF8String);
    // An image of raw HTML has the size its tag asks for.
    mdcore_inline pictures[4];
    long found = mdcore_block_inlines(ctx, 2, 0, pictures, 4);
    EXPECT(found == 2, "the paragraph of pictures has %ld items", found);
    if (found == 2) {
        EXPECT(pictures[0].kind == MDCORE_INLINE_IMAGE && pictures[0].width == 128 && pictures[0].width_part == 0,
               "the first picture asks for %g points, %g of the text", pictures[0].width, pictures[0].width_part);
        EXPECT(pictures[1].width == 0 && fabs(pictures[1].width_part - 0.5) < 0.001,
               "the second picture asks for %g points, %g of the text", pictures[1].width, pictures[1].width_part);
    }
    int aligns[4] = {-1, -1, -1, -1};
    EXPECT(mdcore_table_aligns(ctx, 1, aligns, 4) == 3, "the table has no 3 columns");
    EXPECT(aligns[0] == 1 && aligns[1] == 2 && aligns[2] == 0, "the columns are aligned %d %d %d", aligns[0], aligns[1], aligns[2]);
    EXPECT(mdcore_table_aligns(ctx, 0, aligns, 4) == 0, "a paragraph has columns");
    mdcore_destroy(ctx);
}

// A formula and a diagram as pictures for a book: SVG with no text for a
// formula, and the drawing of a diagram in a context.
static void test_book_pictures(void) {
    void *ctx = paper_renderer("Inline $x^2$ and $\\nosuchcommand$.\n\n```mermaid\ngraph LR\n    A[Start] --> B[Done]\n```\n", 12);
    lay_out(ctx, 0, 0);
    mdcore_inline items[4];
    EXPECT(mdcore_block_inlines(ctx, 0, 0, items, 4) == 2, "the paragraph has no 2 formulas");
    double width = 0, height = 0, depth = 0;
    long length = 0;
    const char *svg = mdcore_formula_svg(ctx, 0, 0, items[0].from, &width, &height, &depth, &length);
    EXPECT(svg != NULL && length > 0, "no SVG for a formula");
    if (svg) {
        NSData *data = [NSData dataWithBytes:svg length:length];
        NSError *error = nil;
        NSXMLDocument *xml = [[NSXMLDocument alloc] initWithData:data options:0 error:&error];
        EXPECT(xml != nil, "the SVG of a formula is no XML: %s", error.localizedDescription.UTF8String);
        EXPECT([xml.rootElement.name isEqualToString:@"svg"], "the SVG of a formula has the root %s", xml.rootElement.name.UTF8String);
        EXPECT([xml nodesForXPath:@"//*[local-name()='path']" error:nil].count >= 2, "the formula has no glyph outlines");
        EXPECT([xml nodesForXPath:@"//*[local-name()='text']" error:nil].count == 0, "the formula has text");
    }
    EXPECT(width > 0.5 && width < 3 && height > 0.5 && height < 2 && depth >= 0 && depth < 1,
           "x^2 is %.2f em wide, %.2f high, %.2f deep", width, height, depth);
    EXPECT(mdcore_formula_svg(ctx, 0, 0, items[1].from, &width, &height, &depth, &length) == NULL,
           "a formula with an error has an SVG");
    EXPECT(mdcore_formula_svg(ctx, 0, 0, 0, &width, &height, &depth, &length) == NULL,
           "text that is no formula has an SVG");

    width = height = 0;
    EXPECT(!mdcore_figure_picture(ctx, 0, NULL, &width, &height), "a paragraph has a figure");
    EXPECT(mdcore_figure_picture(ctx, 1, NULL, &width, &height) && width > 20 && height > 10,
           "the diagram has no size: %.1f by %.1f", width, height);
    size_t w = (size_t)ceil(width * 2), h = (size_t)ceil(height * 2);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef bitmap = CGBitmapContextCreate(NULL, w, h, 8, w * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextTranslateCTM(bitmap, 0, h);
    CGContextScaleCTM(bitmap, 2, -2);
    EXPECT(mdcore_figure_picture(ctx, 1, bitmap, &width, &height), "the diagram is not drawn");
    const uint8_t *pixels = CGBitmapContextGetData(bitmap);
    size_t drawn = 0;
    for (size_t i = 0; i < w * h; i++) drawn += pixels[i * 4 + 3] > 0;
    EXPECT(drawn > w * h / 50, "the drawing of the diagram has %zu of %zu pixels", drawn, w * h);
    CGContextRelease(bitmap);
    mdcore_destroy(ctx);
}

static void *caret_renderer(const char *markdown, const char *typed) {
    void *ctx = paper_renderer(markdown, 12);
    EXPECT(mdcore_caret_set_in(ctx, 0, PAPER_HEIGHT), "no caret in \"%s\"", markdown);
    mdcore_insert(ctx, typed, (long)strlen(typed));
    return ctx;
}

static void expect_source(void *ctx, const char *expected) {
    long length = 0;
    const char *source = mdcore_source(ctx, &length);
    EXPECT(length == (long)strlen(expected) && memcmp(source, expected, length) == 0,
           "the source is \"%.*s\", not \"%s\"", (int)length, source, expected);
    mdcore_destroy(ctx);
}

static void test_caret_leaves_empty_html(void) {
    void *ctx = caret_renderer("", "<div>");
    mdcore_insert_break(ctx);
    mdcore_insert(ctx, "x", 1);
    expect_source(ctx, "<div>\nx");

    ctx = caret_renderer("", "<div>");
    mdcore_set_focused(ctx, false);
    mdcore_set_focused(ctx, true);
    mdcore_insert(ctx, "x", 1);
    expect_source(ctx, "<div>x");

    ctx = caret_renderer("<!-- c -->\n\n", "");
    mdcore_insert_break(ctx);
    mdcore_caret_move(ctx, MDCORE_MOVE_DOWN, false);
    expect_source(ctx, "\n<!-- c -->\n\n");
}

static void test_find_rects(void) {
    void *ctx = paper_renderer("One word.\n\nA Word and a word.\n\n```\nno match\n```\n", 12);
    lay_out(ctx, 0, 0);
    long index, total;
    double top, height;
    EXPECT(mdcore_find(ctx, "word", 4, false, false, false, &index, &total, &top, &height) && index == 1 && total == 3,
           "%ld of %ld matches", index, total);
    mdcore_rect rects[4], active;
    EXPECT(mdcore_find_rects(ctx, false, 0, 1e6, rects, 4) == 3, "not a rectangle for each match");
    EXPECT(rects[0].x > 20 && rects[0].width > 15 && rects[1].y > rects[0].y + rects[0].height && rects[2].y == rects[1].y && rects[2].x > rects[1].x,
           "the matches are at other places");
    mdcore_find(ctx, "word", 4, false, false, false, &index, &total, &top, &height);
    EXPECT(mdcore_find_rects(ctx, true, 0, 1e6, &active, 1) == 1 && memcmp(&active, &rects[1], sizeof active) == 0,
           "the match of the reader is at another place");
    EXPECT(mdcore_find_rects(ctx, false, 0, rects[0].y + rects[0].height / 2, rects, 4) == 1, "a match out of the range");
    mdcore_find(ctx, "", 0, false, false, false, &index, &total, &top, &height);
    EXPECT(mdcore_find_rects(ctx, false, 0, 1e6, rects, 4) == 0, "matches after the search");
    mdcore_destroy(ctx);

    NSMutableString *table = [NSMutableString stringWithString:@"> "];
    for (int i = 0; i < 12; i++) [table appendString:@"| a column of words "];
    [table appendString:@"| zebra |\n> "];
    for (int i = 0; i < 13; i++) [table appendString:@"|---"];
    [table appendString:@"|\n"];
    ctx = paper_renderer(table.UTF8String, 12);
    lay_out(ctx, 0, 0);
    EXPECT(mdcore_find(ctx, "bra", 3, false, false, false, &index, &total, &top, &height) && mdcore_find_rects(ctx, false, 0, 1e6, rects, 4) == 1,
           "no match in a table that is made smaller");
    EXPECT(rects[0].x > 0 && rects[0].x + rects[0].width < PAPER_WIDTH, "the match is out of the paper: %g to %g", rects[0].x, rects[0].x + rects[0].width);
    bool upstream;
    long first = (long)[table rangeOfString:@"bra"].location;
    long found = mdcore_source_at(ctx, rects[0].x + 0.5, rects[0].y + rects[0].height / 2, &upstream);
    EXPECT(found == first, "a point on the match is at %ld, not at %ld", found, first);
    mdcore_rect selected;
    EXPECT(mdcore_source_rects(ctx, first, first + 3, &selected, 1) == 1 && fabs(selected.x - rects[0].x) < 0.6 && fabs(selected.width - rects[0].width) < 0.6,
           "a selection of the match is at %g, not at %g", selected.x, rects[0].x);
    mdcore_destroy(ctx);

    on_screen = true;
    ctx = paper_renderer("> [!faq]- Why?\n> needle\n\nOne.\n\nTwo.\n", 12);
    on_screen = false;
    lay_out(ctx, 0, 0);
    double origin, all;
    mdcore_page_area(ctx, &origin, &all);
    mdcore_note_scroll(ctx, origin + all - 10);
    EXPECT(mdcore_find(ctx, "needle", 6, false, false, false, &index, &total, &top, &height), "no match in a closed alert");
    double after, more;
    mdcore_page_area(ctx, &after, &more);
    EXPECT(after == origin && more > all, "the top of the paper moved from %g to %g", origin, after);
    mdcore_destroy(ctx);
}

static bool inked(const uint8_t *pixels, size_t stride, double y) {
    const uint8_t *row = pixels + (size_t)(y * 2) * stride;
    for (size_t i = 3; i < stride; i += 4) if (row[i] > 0) return true;
    return false;
}

static void test_edges_of_the_document(void) {
    void *ctx = paper_renderer("```\nfirst\n```\n\n```\nlast\n```\n", 12);
    lay_out(ctx, 0, 0);
    long pages = mdcore_paper_pages(ctx);
    double top, height;
    EXPECT(pages == 1 && mdcore_paper_page(ctx, 0, &top, &height), "%ld pages", pages);
    size_t rows = (size_t)(height + 20) * 2, stride = (size_t)PAPER_WIDTH * 2 * 4;
    uint8_t *pixels = calloc(rows, stride);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef cg = CGBitmapContextCreate(pixels, stride / 4, rows, 8, stride, space, (uint32_t)kCGImageAlphaPremultipliedLast);
    CGContextTranslateCTM(cg, 0, rows);
    CGContextScaleCTM(cg, 2, -2);
    CGContextTranslateCTM(cg, 0, 10);
    mdcore_paper_draw(ctx, 0, cg);
    EXPECT(inked(pixels, stride, 9.5), "the top edge of the first block is cut");
    EXPECT(inked(pixels, stride, 10 + height), "the bottom edge of the last block is cut");
    EXPECT(!inked(pixels, stride, 8) && !inked(pixels, stride, 12 + height), "ink far from the page");
    CGContextRelease(cg);
    CGColorSpaceRelease(space);
    free(pixels);
    mdcore_destroy(ctx);
}

static void test_pointer_on_a_pinned_header(void) {
    NSMutableString *source = [NSMutableString stringWithString:@"Before\n\n| Alpha | Beta |\n|---|---|\n"];
    for (int row = 1; row <= 40; row++) [source appendFormat:@"| a%d | b%d |\n", row, row];
    void *ctx = mdcore_create(NULL);
    mdcore_set_markdown(ctx, source.UTF8String, (long)source.length);
    mdcore_resize(ctx, 600, 400, 1);
    mdcore_set_top_inset(ctx, 50);
    mdcore_table_cell head, cell;
    double y = 0;
    while (y < 400 && !mdcore_table_cell_at(ctx, 60, y, &head)) y += 4;
    EXPECT(y < 400 && head.row == 0, "no header row");
    EXPECT(mdcore_header_over(ctx, head.y + 2) == 0, "the header is over itself");

    double scroll = head.y + 10 * head.height, room = 8, top = scroll + 50 + room;
    EXPECT(fabs(mdcore_header_over(ctx, top) - head.height - room) < 0.01, "%g points over the rows", mdcore_header_over(ctx, top));
    mdcore_note_scroll(ctx, scroll);
    EXPECT(fabs(mdcore_shown_y(ctx, top + 5) - head.y - 5) < 0.01, "a point on the header is at %g", mdcore_shown_y(ctx, top + 5));
    EXPECT(mdcore_shown_y(ctx, top + head.height + 5) == top + head.height + 5, "a point below the header moved");
    EXPECT(mdcore_table_cell_at(ctx, 60, top + 5, &cell) && cell.row == 0, "the pinned header is row %ld", cell.row);
    EXPECT(mdcore_table_cell_near(ctx, 60, top + 5, 600, &cell) == 1 && cell.row == 0 && fabs(cell.y - top) < 0.01, "the pinned header is at %g", cell.y);
    EXPECT(mdcore_table_cell_at(ctx, 60, top + head.height + 5, &cell) && cell.row > 8, "the row below the header is %ld", cell.row);

    long header = (long)[source rangeOfString:@"Alpha"].location;
    EXPECT(mdcore_caret_set(ctx, head.x + 20, top + head.height / 2), "no caret in the pinned header");
    long caret = mdcore_caret_offset(ctx);
    EXPECT(caret >= header && caret <= header + 5, "the caret of a click on the pinned header is at %ld", caret);

    long from, to;
    double low = top + 5 * head.height;
    mdcore_mouse(ctx, head.x + 20, low, 0);
    mdcore_caret_set(ctx, head.x + 20, low);
    caret = mdcore_caret_offset(ctx);
    mdcore_mouse(ctx, head.x + 20, top + 5, 1);
    EXPECT(mdcore_selection_range(ctx, &from, &to) && from > header + 20 && from < caret && to == caret, "a drag from %ld up to the pinned header selects %ld to %ld", caret, from, to);
    mdcore_destroy(ctx);
}

static void test_picture_in_a_pinned_header(void) {
    if (!MTLCreateSystemDefaultDevice()) return;
    __attribute__((objc_precise_lifetime)) CAMetalLayer *layer = [CAMetalLayer layer];
    NSMutableString *source = [NSMutableString stringWithString:@"Before\n\n| ![](x.png) | Beta |\n|---|---|\n"];
    for (int row = 1; row <= 40; row++) [source appendFormat:@"| a%d | b%d |\n", row, row];
    void *ctx = mdcore_create((__bridge void *)layer);
    mdcore_set_markdown(ctx, source.UTF8String, (long)source.length);
    mdcore_resize(ctx, 600, 400, 1);
    mdcore_image_size size = {.address = "x.png", .length = 5, .width = 20, .height = 20, .pixels_wide = 20};
    mdcore_set_image_sizes(ctx, &size, 1);
    @autoreleasepool { mdcore_draw(ctx, 0); }
    mdcore_table_cell head;
    double y = 0;
    while (y < 400 && !mdcore_table_cell_at(ctx, 60, y, &head)) y += 4;
    double x = head.x;
    mdcore_image image;
    while (x < 600 && !mdcore_image_at(ctx, x, head.y + head.height / 2, &image)) x += 2;
    EXPECT(y < 400 && x < 600, "no picture in the header");
    double in_head = image.y - head.y, scroll = head.y + 10 * head.height;
    long w, h;
    @autoreleasepool { mdcore_draw(ctx, scroll); }
    mdcore_note_scroll(ctx, scroll);
    EXPECT(mdcore_image_shown(ctx, "x.png", 5, &w, &h), "the picture of a pinned header does not show");
    EXPECT(mdcore_image_at(ctx, x, scroll + 8 + head.height / 2, &image) && fabs(image.y - scroll - 8 - in_head) < 1, "the picture of a pinned header is at %g", image.y - scroll);
    double past = head.frame_y + head.frame_height + 20;
    @autoreleasepool { mdcore_draw(ctx, past); }
    EXPECT(!mdcore_image_shown(ctx, "x.png", 5, &w, &h), "the picture shows past the end of its table");
    mdcore_destroy(ctx);
}

static void test_selected_front_rows(void) {
    void *ctx = paper_renderer("---\none: 1\ntwo: 2\nthree: 3\n---\n\nText.\n", 12);
    lay_out(ctx, 0, 0);
    mdcore_front_panel_place panel;
    mdcore_rect rows;
    EXPECT(mdcore_front_panel(ctx, &panel), "no panel");
    EXPECT(!mdcore_front_rows_rect(ctx, &rows), "rows are selected with no drag");
    mdcore_mouse(ctx, 40, panel.y + 14, 0);
    mdcore_mouse(ctx, 40, panel.y + 14 + panel.line, 1);
    EXPECT(mdcore_front_rows_rect(ctx, &rows), "no selected rows");
    EXPECT(rows.y >= panel.y && rows.height > 1.5 * panel.line && rows.height < 2.5 * panel.line, "%g points from %g", rows.height, rows.y);
    long length = 0;
    const char *text = mdcore_selection_reader_copy(ctx, &length);
    NSString *copy = [[NSString alloc] initWithBytes:text length:length encoding:NSUTF8StringEncoding];
    EXPECT([copy containsString:@"one: 1\ntwo: 2"] && ![copy containsString:@"three"], "copied %s", copy.UTF8String);
    mdcore_destroy(ctx);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc < 2) {
            fprintf(stderr, "usage: mdcore-paper-tests <samples folder>\n");
            return 2;
        }
        NSString *samples = @(argv[1]);
        test_full_sample(samples);
        test_pictures_settle();
        test_same_size_replacement();
        test_full_sample_pdf(samples);
        test_text_after_diagram();
        test_book_text();
        test_book_pictures();
        test_caret_leaves_empty_html();
        test_find_rects();
        test_edges_of_the_document();
        test_pointer_on_a_pinned_header();
        test_picture_in_a_pinned_header();
        test_selected_front_rows();
        if (failures > 0) {
            fprintf(stderr, "%d paper tests failed\n", failures);
            return 1;
        }
        printf("paper tests passed\n");
    }
    return 0;
}
