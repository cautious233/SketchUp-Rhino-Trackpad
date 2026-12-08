#pragma once
#include <algorithm>
#include <cmath>

// Input distances are AppKit points, pinch distances are logarithmic scale,
// and timestamps use system uptime in seconds.
struct Motion {
    enum class Kind { Idle, Slide, Zoom };
    Kind kind = Kind::Idle;
    double pinchSum = 0, slideX = 0, slideY = 0;
    double vx = 0, vy = 0, lastMove = -1, startedGlide = -1, lastFrame = -1;
    unsigned moves = 0;

    void stopGlide() {
        vx = vy = 0;
        moves = 0;
        lastMove = startedGlide = lastFrame = -1;
    }
    void fresh() { *this = Motion(); }

    void record(double dx, double dy, double now) {
        if (lastMove < 0 || now - lastMove > 0.09) {
            vx = vy = 0; moves = 0;
        }
        const double dt = moves ? std::max(0.006, std::min(0.06, now-lastMove)) : 1.0/60;
        const double mix = 1 - std::exp(-dt / 0.025);
        vx += mix * (dx/dt - vx);
        vy += mix * (dy/dt - vy);
        lastMove = now;
        ++moves;
    }

    double pinch(double amount, double now) {
        if (amount == 0) return 0;
        if (startedGlide >= 0) stopGlide();
        if (kind == Kind::Zoom) {
            const double weight = std::exp(-std::abs(amount) / 0.015);
            slideX *= weight; slideY *= weight;
            if (amount * vx < 0) stopGlide();
            record(amount, 0, now);
            return amount;
        }
        pinchSum += amount;
        const double threshold = kind == Kind::Slide ? 0.024 : 0.012;
        if (std::abs(pinchSum) < threshold) return 0;
        const double delta = pinchSum - std::copysign(threshold, pinchSum);
        pinchSum = slideX = slideY = 0;
        stopGlide();
        kind = Kind::Zoom;
        if (delta != 0) record(delta, 0, now);
        return delta;
    }
    bool slide(double &dx, double &dy, double now, bool forcePan) {
        if (dx == 0 && dy == 0) return false;
        if (startedGlide >= 0) stopGlide();
        if (kind == Kind::Zoom && !forcePan) {
            slideX += dx; slideY += dy;
            const double length = std::hypot(slideX, slideY);
            if (length <= 3.0) return false;
            dx = slideX * (1.0 - 3.0 / length);
            dy = slideY * (1.0 - 3.0 / length);
        }
        slideX = slideY = 0;
        // Slow changes of finger spacing during a long swipe should not build
        // up to a pinch. A deliberate pinch can still win between scroll events.
        pinchSum *= std::exp(-std::hypot(dx, dy) / 12.0);
        if (kind != Kind::Slide) stopGlide(); // Discard the previous logarithmic zoom velocity.
        kind = Kind::Slide;
        record(dx, dy, now);
        return true;
    }
    void release(double now) {
        if (startedGlide >= 0) return;
        const bool zoom = kind == Kind::Zoom;
        if (moves < 2 || now-lastMove > (zoom ? 0.065 : 0.09)) { stopGlide(); return; }
        const double speed = std::hypot(vx,vy);
        if (speed < (zoom ? 0.14 : 35.0)) { stopGlide(); return; }
        // Zoom glides at a fraction of finger speed. The cap and 60 ms decay
        // limit total extra magnification to exp(0.48 * 0.06), under 3%.
        const double gain = zoom ? std::min(0.32, 0.48/speed) : std::min(1.0, 1300.0/speed);
        const double scale = gain * std::exp(-std::max(0.0,now-lastMove)/0.075);
        vx *= scale; vy *= scale;
        startedGlide = lastFrame = now;
    }
    bool advance(double now, double &dx, double &dy) {
        if (startedGlide < 0 || now <= lastFrame) return false;
        const double dt = now-lastFrame;
        const bool zoom = kind == Kind::Zoom;
        if (dt > 0.10 || now-startedGlide > (zoom ? 0.22 : 0.7) || std::hypot(vx,vy) < (zoom ? 0.012 : 5.0)) { stopGlide(); return false; }
        const double decay = zoom ? 0.060 : 0.14;
        const double residual = std::exp(-dt/decay);
        dx = vx * decay * (1-residual);
        dy = vy * decay * (1-residual);
        vx *= residual; vy *= residual;
        lastFrame = now;
        return true;
    }
};
