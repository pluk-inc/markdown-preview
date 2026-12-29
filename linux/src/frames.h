#pragma once

#include <QImage>
#include <chrono>
#include <condition_variable>
#include <functional>
#include <memory>
#include <mutex>
#include <thread>
#include <vector>

extern "C" {
#include "mdcore.h"
}

struct Frame {
    int width = 0, height = 0;
    quint64 number = 0;
    double y = 0;
    std::vector<mdcore_task> tasks;

    mdcore_shared_image *shared = nullptr;
    void *display = nullptr, *eglImage = nullptr;
    QImage pixels;

    Frame() = default;
    Frame(const Frame &) = delete;
    Frame &operator=(const Frame &) = delete;
    ~Frame();
};
using FramePtr = std::shared_ptr<Frame>;

class Frames {
public:
    Frames(void *eglDisplay, std::function<void()> done);
    ~Frames();
    Frames(const Frames &) = delete;
    Frames &operator=(const Frames &) = delete;

    static void warmUp();

    void *core() const { return m_core; }
    void ask(double y, double target, double height);
    FramePtr newest(int width, int height, std::chrono::milliseconds wait, std::chrono::milliseconds waitForSize);
    quint64 done();
    quint64 asked();
    void refuseShared();
    void rest();

private:
    void run();
    void readTasks(double top, double bottom, std::vector<mdcore_task> *tasks);
    static uint8_t *take(void *user, int width, int height, int *stride);
    static void give(void *user, uint8_t *pixels, bool drawn, bool withWindow);
    static bool share(void *user, mdcore_shared_image *image, bool withWindow);

    void *m_display;
    std::function<void()> m_done;
    void *m_core = nullptr;

    std::mutex m_lock;
    std::condition_variable m_asked, m_made;
    double m_y = 0, m_target = 0, m_height = 0;
    quint64 m_number = 0, m_doneNumber = 0;
    bool m_stops = false, m_refused = false;
    FramePtr m_newest;

    FramePtr m_drawn;
    QImage m_taken;
    std::thread m_thread;
};
