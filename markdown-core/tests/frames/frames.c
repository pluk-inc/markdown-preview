#define EGL_EGLEXT_PROTOTYPES
#define GL_GLEXT_PROTOTYPES
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include <GLES2/gl2ext.h>
#include <cairo.h>
#include <cairo-pdf.h>
#include <dirent.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "mdcore.h"

enum { WIDTH = 800, HEIGHT = 1100 };
static const double PAPER_WIDTH = 504, PAPER_HEIGHT = 712;
static int failures = 0;

typedef struct {
    uint8_t *pixels;
    int width, height;
    int taken, given, drawn;
} Memory;

static uint8_t *take(void *user, int width, int height, int *stride) {
    Memory *m = user;
    m->pixels = realloc(m->pixels, (size_t)(width + 16) * height * 4);
    m->width = width, m->height = height;
    m->taken++;
    *stride = (width + 16) * 4;
    return m->pixels;
}

static void give(void *user, uint8_t *pixels, bool drawn, bool with_window) {
    Memory *m = user;
    m->given++;
    m->drawn += drawn && pixels == m->pixels;
}

static void fail(const char *name, const char *what) {
    failures++;
    fprintf(stderr, "%s: %s\n", name, what);
}

static double now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1e3 + t.tv_nsec / 1e6;
}

static cairo_surface_t *page(const Memory *m) {
    cairo_surface_t *out = cairo_image_surface_create(CAIRO_FORMAT_RGB24, m->width, m->height);
    int stride = cairo_image_surface_get_stride(out);
    uint8_t *to = cairo_image_surface_get_data(out);
    for (int y = 0; y < m->height; y++)
        for (int x = 0; x < m->width; x++) {
            const uint8_t *p = m->pixels + (size_t)y * (m->width + 16) * 4 + x * 4;
            uint32_t rest = 255 - p[3];
            ((uint32_t *)(to + y * stride))[x] = (p[0] + rest) << 16 | (p[1] + rest) << 8 | (p[2] + rest);
        }
    cairo_surface_mark_dirty(out);
    return out;
}

static void compare(const char *name, cairo_surface_t *got, const char *path) {
    cairo_surface_t *want = cairo_image_surface_create_from_png(path);
    int width = cairo_image_surface_get_width(got), height = cairo_image_surface_get_height(got);
    if (cairo_surface_status(want) || cairo_image_surface_get_width(want) != width || cairo_image_surface_get_height(want) != height) {
        fail(name, "no reference picture of this size");
        cairo_surface_destroy(want);
        return;
    }
    const uint8_t *a = cairo_image_surface_get_data(got), *b = cairo_image_surface_get_data(want);
    int row_a = cairo_image_surface_get_stride(got), row_b = cairo_image_surface_get_stride(want);
    long other = 0;
    for (int y = 0; y < height; y++)
        for (int x = 0; x < width; x++)
            for (int c = 0; c < 3; c++)
                if (abs(a[y * row_a + x * 4 + c] - b[y * row_b + x * 4 + c]) > 40) {
                    other++;
                    break;
                }
    printf("%s: %ld pixels differ from the reference\n", name, other);
    if (other > (long)width * height / 1000) fail(name, "the frame does not agree with its reference picture");
    cairo_surface_destroy(want);
}

enum { W = 160, H = 100 };
static uint8_t pixels[W * H * 4];

static void give_images(void *ctx) {
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++) {
            uint8_t *p = pixels + (y * W + x) * 4;
            p[0] = x < W / 2 ? 30 : 230, p[1] = y * 2, p[2] = x < W / 2 ? 230 : 30, p[3] = 255;
        }
    long length, width, height;
    const char *address;
    while ((address = mdcore_image_wanted(ctx, &length, &width, &height))) {
        char copy[256];
        snprintf(copy, sizeof copy, "%.*s", (int)length, address);
        if (width == 0) {
            mdcore_image_size size = {copy, (long)strlen(copy), W, H, W};
            mdcore_set_image_sizes(ctx, &size, 1);
        } else {
            mdcore_set_image_pixels(ctx, copy, (long)strlen(copy), pixels, W, H, W * 4);
        }
    }
}

static void paper_picture(cairo_t *cr, const mdcore_paper_image *at) {
    cairo_surface_t *picture = cairo_image_surface_create_for_data(pixels, CAIRO_FORMAT_ARGB32, W, H, W * 4);
    cairo_save(cr);
    cairo_translate(cr, at->x, at->y);
    cairo_scale(cr, at->w / W, at->h / H);
    cairo_set_source_surface(cr, picture, 0, 0);
    cairo_paint(cr);
    cairo_restore(cr);
    cairo_surface_destroy(picture);
}

static void paper(const char *name, const char *text, long length, const char *out) {
    void *ctx = mdcore_create(NULL);
    mdcore_style style = {.body_size = 12, .line_height = 1.6, .text = {0, 0, 0, 255}, .secondary = {100, 100, 100, 255}, .link = {0, 0, 200, 255}, .paper = PAPER_HEIGHT};
    mdcore_set_style(ctx, &style);
    mdcore_set_markdown(ctx, text, length);
    mdcore_resize(ctx, PAPER_WIDTH, PAPER_HEIGHT, 1);
    for (int i = 0; i < 10 && !mdcore_paper_lay_out(ctx); i++) {
        give_images(ctx);
    }
    char path[1024];
    snprintf(path, sizeof path, "%s/%s.pdf", out, name);
    cairo_surface_t *pdf = cairo_pdf_surface_create(path, 612, 792);
    cairo_t *cr = cairo_create(pdf);
    long pages = mdcore_paper_pages(ctx);
    for (long i = 0; i < pages; i++) {
        cairo_save(cr);
        cairo_translate(cr, 54, 36);
        cairo_surface_t *content = cairo_recording_surface_create(CAIRO_CONTENT_COLOR_ALPHA, NULL);
        cairo_t *drawing = cairo_create(content);
        mdcore_paper_draw(ctx, i, drawing);
        mdcore_paper_image images[16];
        long count = mdcore_paper_images(ctx, i, images, 16);
        if (count > 16) fail(name, "a page of paper has more pictures than the test can hold");
        for (long j = 0; j < count && j < 16; j++) paper_picture(drawing, &images[j]);
        double x, y, width, height;
        cairo_recording_surface_ink_extents(content, &x, &y, &width, &height);
        if (width < 10 || height < 10) fail(name, "a page of paper is empty");
        if (x < -20 || y < -20 || x + width > PAPER_WIDTH + 20 || y + height > PAPER_HEIGHT + 20) fail(name, "a page of paper has something outside it");
        if (cairo_status(drawing) != CAIRO_STATUS_SUCCESS) fail(name, "a page of paper was not drawn whole");
        cairo_destroy(drawing);
        cairo_set_source_surface(cr, content, 0, 0);
        cairo_paint(cr);
        cairo_surface_destroy(content);
        cairo_restore(cr);
        cairo_show_page(cr);
    }
    if (pages < 1) fail(name, "no page of paper");
    if (cairo_status(cr)) fail(name, cairo_status_to_string(cairo_status(cr)));
    cairo_destroy(cr);
    cairo_surface_finish(pdf);
    if (cairo_surface_status(pdf)) fail(name, "the PDF was not written");
    cairo_surface_destroy(pdf);
    mdcore_destroy(ctx);
}

static void sample(const char *folder, const char *file, const char *references, const char *out) {
    char path[1024], name[256];
    snprintf(name, sizeof name, "%.*s", (int)(strlen(file) - 3), file);
    snprintf(path, sizeof path, "%s/%s", folder, file);
    FILE *f = fopen(path, "rb");
    if (!f) {
        fail(name, "cannot be read");
        return;
    }
    fseek(f, 0, SEEK_END);
    long length = ftell(f);
    rewind(f);
    char *text = malloc(length + 1);
    length = (long)fread(text, 1, length, f);
    fclose(f);

    Memory memory = {0};
    mdcore_surface surface = {&memory, take, give};
    void *ctx = mdcore_create(&surface);
    mdcore_set_markdown(ctx, text, length);
    mdcore_resize(ctx, WIDTH, HEIGHT, 1);
    double start = now();
    mdcore_draw(ctx, 0);
    double first = now() - start;
    for (int i = 0; i < 20 && (mdcore_wants_figures(ctx) || mdcore_wants_images(ctx)); i++) {
        give_images(ctx);
        mdcore_draw_figures(ctx);
        mdcore_draw(ctx, 0);
    }
    start = now();
    mdcore_draw(ctx, 0);
    printf("%s: first frame %.1f ms, the last %.1f ms\n", name, first, now() - start);
    if (memory.taken != memory.given || memory.drawn != memory.given) {
        fail(name, "a frame was not drawn");
    } else {
        cairo_surface_t *picture = page(&memory);
        snprintf(path, sizeof path, "%s/%s.png", out, name);
        cairo_surface_write_to_png(picture, path);
        if (strcmp(references, "-")) {
            snprintf(path, sizeof path, "%s/%s.png", references, name);
            compare(name, picture, path);
        }
        cairo_surface_destroy(picture);
    }
    mdcore_destroy(ctx);
    paper(name, text, length, out);
    free(memory.pixels);
    free(text);
}

typedef struct {
    Memory memory;
    mdcore_shared_image *held[8];
    int count, asked;
    bool refuses;
} Host;

static uint8_t *host_take(void *user, int width, int height, int *stride) {
    return take(&((Host *)user)->memory, width, height, stride);
}

static void host_give(void *user, uint8_t *pixels, bool drawn, bool with_window) {
    give(&((Host *)user)->memory, pixels, drawn, with_window);
}

static bool host_share(void *user, mdcore_shared_image *image, bool with_window) {
    Host *h = user;
    h->asked++;
    if (h->refuses || h->count == 8) return false;
    h->held[h->count++] = image;
    return true;
}

static uint8_t *import_pixels(const mdcore_shared_image *image) {
    EGLDisplay display = eglGetPlatformDisplay(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, NULL);
    if (!eglInitialize(display, NULL, NULL) || !eglBindAPI(EGL_OPENGL_ES_API)) return NULL;
    EGLContext context = eglCreateContext(display, EGL_NO_CONFIG_KHR, EGL_NO_CONTEXT, (EGLint[]){EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE});
    if (!context || !eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, context)) return NULL;
    static const EGLint names[4][5] = {
        {EGL_DMA_BUF_PLANE0_FD_EXT, EGL_DMA_BUF_PLANE0_OFFSET_EXT, EGL_DMA_BUF_PLANE0_PITCH_EXT, EGL_DMA_BUF_PLANE0_MODIFIER_LO_EXT, EGL_DMA_BUF_PLANE0_MODIFIER_HI_EXT},
        {EGL_DMA_BUF_PLANE1_FD_EXT, EGL_DMA_BUF_PLANE1_OFFSET_EXT, EGL_DMA_BUF_PLANE1_PITCH_EXT, EGL_DMA_BUF_PLANE1_MODIFIER_LO_EXT, EGL_DMA_BUF_PLANE1_MODIFIER_HI_EXT},
        {EGL_DMA_BUF_PLANE2_FD_EXT, EGL_DMA_BUF_PLANE2_OFFSET_EXT, EGL_DMA_BUF_PLANE2_PITCH_EXT, EGL_DMA_BUF_PLANE2_MODIFIER_LO_EXT, EGL_DMA_BUF_PLANE2_MODIFIER_HI_EXT},
        {EGL_DMA_BUF_PLANE3_FD_EXT, EGL_DMA_BUF_PLANE3_OFFSET_EXT, EGL_DMA_BUF_PLANE3_PITCH_EXT, EGL_DMA_BUF_PLANE3_MODIFIER_LO_EXT, EGL_DMA_BUF_PLANE3_MODIFIER_HI_EXT},
    };
    EGLint list[64] = {EGL_WIDTH, image->width, EGL_HEIGHT, image->height, EGL_LINUX_DRM_FOURCC_EXT, (EGLint)image->fourcc};
    int n = 6;
    bool modified = image->modifier != 0x00ffffffffffffffULL;
    for (int i = 0; i < image->planes; i++) {
        EGLint values[5] = {image->fds[i], image->offsets[i], image->strides[i], (EGLint)image->modifier, (EGLint)(image->modifier >> 32)};
        for (int k = 0; k < (modified ? 5 : 3); k++) list[n++] = names[i][k], list[n++] = values[k];
    }
    list[n] = EGL_NONE;
    PFNEGLCREATEIMAGEKHRPROC create = (PFNEGLCREATEIMAGEKHRPROC)eglGetProcAddress("eglCreateImageKHR");
    PFNEGLDESTROYIMAGEKHRPROC destroy = (PFNEGLDESTROYIMAGEKHRPROC)eglGetProcAddress("eglDestroyImageKHR");
    PFNGLEGLIMAGETARGETTEXTURE2DOESPROC target = (PFNGLEGLIMAGETARGETTEXTURE2DOESPROC)eglGetProcAddress("glEGLImageTargetTexture2DOES");
    EGLImageKHR imported = create(display, EGL_NO_CONTEXT, EGL_LINUX_DMA_BUF_EXT, NULL, list);
    uint8_t *pixels = NULL;
    if (imported) {
        GLuint texture, frame;
        glGenTextures(1, &texture);
        glBindTexture(GL_TEXTURE_2D, texture);
        target(GL_TEXTURE_2D, imported);
        glGenFramebuffers(1, &frame);
        glBindFramebuffer(GL_FRAMEBUFFER, frame);
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, texture, 0);
        if (glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE) {
            pixels = malloc((size_t)image->width * image->height * 4);
            glReadPixels(0, 0, image->width, image->height, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
        }
        glDeleteFramebuffers(1, &frame);
        glDeleteTextures(1, &texture);
        destroy(display, imported);
    }
    eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    eglDestroyContext(display, context);
    return pixels;
}

static bool same_pixels(const uint8_t *pixels, const Memory *memory) {
    if (!pixels) return false;
    int differ = 0, inked = 0;
    for (int y = 0; y < memory->height; y++) {
        const uint8_t *a = pixels + (size_t)y * memory->width * 4, *b = memory->pixels + (size_t)y * (memory->width + 16) * 4;
        for (int x = 0; x < memory->width * 4; x++) {
            differ += abs(a[x] - b[x]) > 1;
            inked += b[x] != 0;
        }
    }
    return inked > 0 && differ == 0;
}

static void shared(void) {
    const char *name = "shared frames";
    Host host = {0};
    mdcore_surface surface = {&host, host_take, host_give, host_share};
    void *ctx = mdcore_create(&surface);
    mdcore_set_markdown(ctx, "# Shared", 8);
    mdcore_resize(ctx, WIDTH, HEIGHT, 1);
    mdcore_draw(ctx, 0);
    if (host.asked == 0) {
        if (host.memory.drawn != 1) fail(name, "no frame where the driver cannot share");
        printf("%s: the driver cannot share\n", name);
    } else {
        uint8_t *pixels = import_pixels(host.held[0]);
        mdcore_draw(ctx, 0);
        if (host.count != 2 || host.memory.taken != 0) {
            fail(name, "a frame that the host took also went to memory");
        } else {
            mdcore_shared_image *first = host.held[0], *second = host.held[1];
            if (first == second) fail(name, "a frame was drawn over one that the host still has");
            if (first->width != WIDTH || first->height != HEIGHT || first->planes < 1 || fcntl(first->fds[0], F_GETFD) < 0) fail(name, "an image is not whole");
            first->release(first);
            mdcore_draw(ctx, 0);
            if (host.count != 3 || host.held[2] != first) fail(name, "an image that came back is not used again");
            int late = second->fds[0];
            first->release(first);
            mdcore_release_drawables(ctx);
            second->release(second);
            if (fcntl(late, F_GETFD) >= 0) fail(name, "an image that came back late stays open");
        }
        int asked = host.asked;
        host.refuses = true;
        mdcore_draw(ctx, 0);
        mdcore_draw(ctx, 0);
        if (host.asked != asked + 1) fail(name, "a host that refused is asked again");
        if (host.memory.drawn != 2) fail(name, "a refused frame did not go to memory");
        if (!same_pixels(pixels, &host.memory)) fail(name, "a shared frame has other pixels than one in memory");
        free(pixels);
        printf("%s: checked\n", name);
    }
    mdcore_destroy(ctx);
    free(host.memory.pixels);
}

int main(int count, char **arguments) {
    if (count != 4) {
        fprintf(stderr, "usage: frames <samples> <reference pictures, or - for none> <output>\n");
        return 2;
    }
    shared();
    struct dirent **files;
    int n = scandir(arguments[1], &files, NULL, alphasort);
    int drawn = 0;
    for (int i = 0; i < n; i++) {
        size_t length = strlen(files[i]->d_name);
        if (length > 3 && !strcmp(files[i]->d_name + length - 3, ".md")) {
            sample(arguments[1], files[i]->d_name, arguments[2], arguments[3]);
            drawn++;
        }
    }
    if (!drawn) fail(arguments[1], "no samples");
    printf(failures ? "frame tests failed: %d\n" : "frame tests passed\n", failures);
    return failures ? 1 : 0;
}
