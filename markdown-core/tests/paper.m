// Tests of paper (print and export) through the C API of the core, with no
// window and no GPU: a renderer with no surface (mdcore_create(NULL)) lays
// out a full document for a page height.
//
//   mdcore-paper-tests <samples folder>
//
// test.sh builds and runs it. It prints one line for each failure and
// exits with 1 when one failed.
#import <Foundation/Foundation.h>
#import <CoreText/CoreText.h>
#import <PDFKit/PDFKit.h>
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

static void *paper_renderer(const char *markdown, double body_size) {
    void *ctx = mdcore_create(NULL);
    CTFontRef body = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, body_size, NULL);
    CTFontRef bold = CTFontCreateCopyWithSymbolicTraits(body, body_size, NULL, kCTFontTraitBold, kCTFontTraitBold);
    CTFontRef mono = CTFontCreateUIFontForLanguage(kCTFontUIFontUserFixedPitch, body_size, NULL);
    mdcore_style style = {
        .body_font = body, .bold_font = bold, .heading_font = bold, .code_font = mono,
        .body_size = body_size, .line_height = 1.6,
        .text = {0, 0, 0, 255}, .secondary = {100, 100, 100, 255}, .link = {0, 0, 200, 255},
        .paper = PAPER_HEIGHT,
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

// The full sample as a PDF: the pages have the size of the paper, and
// PDFKit finds the text of the document in them, inside the margins.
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
        // The text is inside the margins.
        if (string.length > 0) {
            NSRect used = [[page selectionForRange:NSMakeRange(0, string.length)] boundsForPage:page];
            EXPECT(NSMinX(used) >= 54 - 1 && NSMaxX(used) <= 612 - 54 + 1, "page %lu: text from x %f to %f", (unsigned long)i, NSMinX(used), NSMaxX(used));
            EXPECT(NSMinY(used) >= 43.2 - 1 && NSMaxY(used) <= 792 - 36 + 1, "page %lu: text from y %f to %f", (unsigned long)i, NSMinY(used), NSMaxY(used));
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

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc < 2) {
            fprintf(stderr, "usage: mdcore-paper-tests <samples folder>\n");
            return 2;
        }
        NSString *samples = @(argv[1]);
        test_full_sample(samples);
        test_pictures_settle();
        test_full_sample_pdf(samples);
        test_text_after_diagram();
        if (failures > 0) {
            fprintf(stderr, "%d paper tests failed\n", failures);
            return 1;
        }
        printf("paper tests passed\n");
    }
    return 0;
}
