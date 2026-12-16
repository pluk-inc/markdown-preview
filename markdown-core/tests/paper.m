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

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc < 2) {
            fprintf(stderr, "usage: mdcore-paper-tests <samples folder>\n");
            return 2;
        }
        NSString *samples = @(argv[1]);
        test_full_sample(samples);
        test_pictures_settle();
        if (failures > 0) {
            fprintf(stderr, "%d paper tests failed\n", failures);
            return 1;
        }
        printf("paper tests passed\n");
    }
    return 0;
}
