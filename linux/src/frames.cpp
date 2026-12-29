#include "frames.h"

#include <EGL/egl.h>
#include <EGL/eglext.h>

namespace {

PFNEGLCREATEIMAGEKHRPROC createImage() {
    static const auto f = reinterpret_cast<PFNEGLCREATEIMAGEKHRPROC>(eglGetProcAddress("eglCreateImageKHR"));
    return f;
}

PFNEGLDESTROYIMAGEKHRPROC destroyImage() {
    static const auto f = reinterpret_cast<PFNEGLDESTROYIMAGEKHRPROC>(eglGetProcAddress("eglDestroyImageKHR"));
    return f;
}

}

Frame::~Frame() {
    if (eglImage)
        destroyImage()(display, eglImage);
    if (shared)
        shared->release(shared);
}

Frames::Frames(void *eglDisplay, std::function<void()> done) : m_display(eglDisplay), m_done(std::move(done)) {
    mdcore_surface surface{this, take, give, m_display && createImage() && destroyImage() ? share : nullptr};
    m_core = mdcore_create(&surface);
    m_thread = std::thread([this] { run(); });
}

Frames::~Frames() {
    {
        std::lock_guard guard(m_lock);
        m_stops = true;
    }
    m_asked.notify_one();
    m_thread.join();
    m_newest.reset();
    m_drawn.reset();
    mdcore_destroy(m_core);
}

void Frames::warmUp() {
    QImage pixels(16, 16, QImage::Format_RGBA8888_Premultiplied);
    mdcore_surface surface{&pixels,
                           [](void *user, int, int, int *stride) {
                               auto *image = static_cast<QImage *>(user);
                               *stride = int(image->bytesPerLine());
                               return image->bits();
                           },
                           [](void *, uint8_t *, bool, bool) {}, nullptr};
    void *core = mdcore_create(&surface);
    mdcore_set_markdown(core, "a", 1);
    mdcore_resize(core, pixels.width(), pixels.height(), 1);
    mdcore_draw(core, 0);
    mdcore_destroy(core);
}

void Frames::ask(double y, double target, double height) {
    {
        std::lock_guard guard(m_lock);
        m_y = y;
        m_target = target;
        m_height = height;
        ++m_number;
    }
    m_asked.notify_one();
}

FramePtr Frames::newest(int width, int height, std::chrono::milliseconds wait, std::chrono::milliseconds waitForSize) {
    std::unique_lock lock(m_lock);
    const auto start = std::chrono::steady_clock::now();
    while (m_doneNumber < m_number) {
        const bool fits = m_newest && m_newest->width == width && m_newest->height == height;
        if (m_made.wait_until(lock, start + (fits ? wait : waitForSize)) == std::cv_status::timeout)
            break;
    }
    return m_newest;
}

quint64 Frames::done() {
    std::lock_guard guard(m_lock);
    return m_doneNumber;
}

quint64 Frames::asked() {
    std::lock_guard guard(m_lock);
    return m_number;
}

void Frames::refuseShared() {
    std::lock_guard guard(m_lock);
    m_refused = true;
}

void Frames::rest() {
    FramePtr old;
    {
        std::lock_guard guard(m_lock);
        if (m_doneNumber < m_number)
            return;
        old = std::move(m_newest);
    }
    old.reset();
    mdcore_release_drawables(m_core);
}

void Frames::run() {
    std::unique_lock lock(m_lock);
    for (;;) {
        m_asked.wait(lock, [this] { return m_stops || m_doneNumber < m_number; });
        if (m_stops)
            break;
        const double y = m_y, target = m_target, height = m_height;
        const quint64 number = m_number;
        lock.unlock();

        mdcore_draw_toward(m_core, y, target);
        FramePtr old;
        if (m_drawn) {
            m_drawn->number = number;
            m_drawn->y = y;
            readTasks(y, y + height, &m_drawn->tasks);
        }

        lock.lock();
        m_doneNumber = number;
        if (m_drawn) {
            old = std::move(m_newest);
            m_newest = std::move(m_drawn);
            m_drawn.reset();
        }
        lock.unlock();
        m_made.notify_all();
        old.reset();
        m_done();
        lock.lock();
    }
    lock.unlock();
    mdcore_thread_end();
}

void Frames::readTasks(double top, double bottom, std::vector<mdcore_task> *tasks) {
    tasks->resize(32);
    long count = mdcore_tasks(m_core, top, bottom, tasks->data(), long(tasks->size()));
    if (count > long(tasks->size())) {
        tasks->resize(size_t(count));
        count = std::min(count, mdcore_tasks(m_core, top, bottom, tasks->data(), count));
    }
    tasks->resize(size_t(count));
}

uint8_t *Frames::take(void *user, int width, int height, int *stride) {
    auto *self = static_cast<Frames *>(user);
    self->m_taken = QImage(width, height, QImage::Format_RGBA8888_Premultiplied);
    *stride = int(self->m_taken.bytesPerLine());
    return self->m_taken.isNull() ? nullptr : self->m_taken.bits();
}

void Frames::give(void *user, uint8_t *, bool drawn, bool) {
    auto *self = static_cast<Frames *>(user);
    if (drawn) {
        auto frame = std::make_shared<Frame>();
        frame->width = self->m_taken.width();
        frame->height = self->m_taken.height();
        frame->pixels = std::move(self->m_taken);
        self->m_drawn = std::move(frame);
    }
    self->m_taken = QImage();
}

bool Frames::share(void *user, mdcore_shared_image *image, bool) {
    auto *self = static_cast<Frames *>(user);
    {
        std::lock_guard guard(self->m_lock);
        if (self->m_refused)
            return false;
    }
    static constexpr EGLint fd[] = {EGL_DMA_BUF_PLANE0_FD_EXT, EGL_DMA_BUF_PLANE1_FD_EXT, EGL_DMA_BUF_PLANE2_FD_EXT, EGL_DMA_BUF_PLANE3_FD_EXT};
    static constexpr EGLint offset[] = {EGL_DMA_BUF_PLANE0_OFFSET_EXT, EGL_DMA_BUF_PLANE1_OFFSET_EXT, EGL_DMA_BUF_PLANE2_OFFSET_EXT, EGL_DMA_BUF_PLANE3_OFFSET_EXT};
    static constexpr EGLint pitch[] = {EGL_DMA_BUF_PLANE0_PITCH_EXT, EGL_DMA_BUF_PLANE1_PITCH_EXT, EGL_DMA_BUF_PLANE2_PITCH_EXT, EGL_DMA_BUF_PLANE3_PITCH_EXT};
    static constexpr EGLint low[] = {EGL_DMA_BUF_PLANE0_MODIFIER_LO_EXT, EGL_DMA_BUF_PLANE1_MODIFIER_LO_EXT, EGL_DMA_BUF_PLANE2_MODIFIER_LO_EXT, EGL_DMA_BUF_PLANE3_MODIFIER_LO_EXT};
    static constexpr EGLint high[] = {EGL_DMA_BUF_PLANE0_MODIFIER_HI_EXT, EGL_DMA_BUF_PLANE1_MODIFIER_HI_EXT, EGL_DMA_BUF_PLANE2_MODIFIER_HI_EXT, EGL_DMA_BUF_PLANE3_MODIFIER_HI_EXT};
    constexpr quint64 noModifier = 0x00ffffffffffffffULL;
    std::vector<EGLint> attributes{EGL_WIDTH, image->width, EGL_HEIGHT, image->height,
                                   EGL_LINUX_DRM_FOURCC_EXT, EGLint(image->fourcc)};
    for (int i = 0; i < image->planes && i < 4; ++i) {
        attributes.insert(attributes.end(), {fd[i], image->fds[i], offset[i], image->offsets[i], pitch[i], image->strides[i]});
        if (image->modifier != noModifier)
            attributes.insert(attributes.end(), {low[i], EGLint(image->modifier & 0xffffffff), high[i], EGLint(image->modifier >> 32)});
    }
    attributes.push_back(EGL_NONE);
    const EGLImageKHR made = createImage()(self->m_display, EGL_NO_CONTEXT, EGL_LINUX_DMA_BUF_EXT, nullptr, attributes.data());
    if (made == EGL_NO_IMAGE_KHR)
        return false;
    auto frame = std::make_shared<Frame>();
    frame->width = image->width;
    frame->height = image->height;
    frame->shared = image;
    frame->display = self->m_display;
    frame->eglImage = made;
    self->m_drawn = std::move(frame);
    return true;
}
