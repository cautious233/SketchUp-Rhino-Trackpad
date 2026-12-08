#import <AppKit/AppKit.h>
#include <cmath>
#include <vector>
#include "motion.hpp"
#include <ruby.h>

namespace {
struct Sample {
    unsigned long sequence;
    int mode; // 0 orbit/standard view, 1 pan, 2 zoom
    double x, y, dx, dy, width, height;
};
id monitor, mainObserver;
__weak NSWindow *document;
std::vector<Sample> pending;
unsigned long sequence;
bool tracking, mayBegin, handled;
double lastPinch = -100;
Motion motion;
Sample coastSample{};
__weak NSView *touchView;
bool addedIndirect = false;
id firstFinger, secondFinger;
NSPoint lastCenter;
double lastSpan, rawTime = -100;
bool rawPair = false;

NSView *renderer(NSView *v) {
    if ([v isKindOfClass:NSClassFromString(@"MacOnScreenRenderingView")])
        return v.subviews.firstObject ?: v;
    for (NSView *child in v.subviews)
        if (NSView *found = renderer(child)) return found;
    return nil;
}

void observeTouches(NSView *v) {
    if (v == touchView) return;
    if (addedIndirect && touchView) touchView.allowedTouchTypes &= ~NSTouchTypeMaskIndirect;
    touchView = v;
    addedIndirect = v && !(v.allowedTouchTypes & NSTouchTypeMaskIndirect);
    if (addedIndirect) v.allowedTouchTypes |= NSTouchTypeMaskIndirect;
}

void reset() {
    pending.clear();
    motion.fresh();
    rawPair = false;
    firstFinger = secondFinger = nil;
    rawTime = -100;
    tracking = mayBegin = handled = false;
    lastPinch = -100;
    ++sequence;
}

NSView *viewport(NSEvent *event) {
    NSWindow *window = event.window;
    if (!window || window != NSApp.mainWindow || window.attachedSheet || NSApp.modalWindow)
        return nil;
    NSView *content = window.contentView;
    NSPoint hit = [content.superview convertPoint:event.locationInWindow fromView:nil];
    NSView *view = [content hitTest:hit];
    Class canvas = NSClassFromString(@"MacOnScreenRenderingView");
    while (view && ![view isKindOfClass:canvas]) view = view.superview;
    return view;
}

void enqueue(Sample sample) {
    if (!pending.empty()) {
        Sample &last = pending.back();
        if (last.sequence == sample.sequence && last.mode == sample.mode) {
            last.dx += sample.dx;
            last.dy += sample.dy;
            return;
        }
    }
    if (pending.size() == 64) pending.erase(pending.begin());
    pending.push_back(sample);
}

void moveCamera(Sample sample) {
    coastSample = sample;
    enqueue(sample);
}

void rawTouches(NSEvent *event, Sample sample) {
    // Only gesture events expose an NSTouch set. Scroll events must never be queried.
    NSSet<NSTouch *> *touches = [event touchesMatchingPhase:NSTouchPhaseTouching inView:nil];
    NSMutableArray<NSTouch *> *pair = [NSMutableArray arrayWithCapacity:2];
    for (NSTouch *t in touches)
        if (t.type == NSTouchTypeIndirect && !t.resting) [pair addObject:t];
    double now = event.timestamp;
    if (pair.count != 2) {
        if (rawPair) {
            if (pair.count < 2 && ![event touchesMatchingPhase:NSTouchPhaseCancelled inView:nil].count)
                motion.release(now);
            else motion.stopGlide();
            rawTime = now;
        } else if (pair.count && [event touchesMatchingPhase:NSTouchPhaseBegan inView:nil].count) {
            motion.stopGlide();
        }
        rawPair = false;
        firstFinger = secondFinger = nil;
        return;
    }
    NSTouch *a = pair[0], *b = pair[1];
    if (a.device != b.device) return;
    NSSize size = a.deviceSize;
    if (size.width <= 0 || size.height <= 0) return;
    NSPoint pa = a.normalizedPosition, pb = b.normalizedPosition;
    NSPoint center = NSMakePoint((pa.x+pb.x)*size.width/2, (pa.y+pb.y)*size.height/2);
    double span = std::hypot((pa.x-pb.x)*size.width, (pa.y-pb.y)*size.height);
    if (span < 1) return;
    bool same = rawPair && (([firstFinger isEqual:a.identity] && [secondFinger isEqual:b.identity]) ||
                            ([firstFinger isEqual:b.identity] && [secondFinger isEqual:a.identity]));
    rawPair = handled = true;
    rawTime = now;
    firstFinger = a.identity;
    secondFinger = b.identity;
    if (!same) {
        motion.fresh();
        ++sequence;
    } else {
        double dx = center.x-lastCenter.x, dy = lastCenter.y-center.y;
        bool pan = event.modifierFlags & NSEventModifierFlagShift;
        sample.sequence = sequence;
        if (!pan && std::abs(span-lastSpan) > 0.95 * std::hypot(dx,dy)) {
            sample.mode = 2;
            sample.dx = motion.pinch(std::log(span/lastSpan), now);
            if (sample.dx != 0) moveCamera(sample);
        } else {
            dx *= 1.7; dy *= 1.7;
            if (motion.slide(dx,dy,now,pan)) {
                sample.mode = pan ? 1 : 0;
                sample.dx = dx; sample.dy = dy;
                moveCamera(sample);
            }
        }
    }
    lastCenter = center;
    lastSpan = span;
}

} // namespace

// Filter only local AppKit events delivered by the SketchUp process.
extern "C" NSEvent *BobonieTrackpadFilterEvent(NSEvent *event) {
    if (event.type != NSEventTypeScrollWheel && event.type != NSEventTypeMagnify && event.type != NSEventTypeGesture) {
        reset(); // A click, key press or application deactivation interrupts coasting.
        return event;
    }
    const bool pinch = event.type == NSEventTypeMagnify;
    if (event.type == NSEventTypeScrollWheel && !event.hasPreciseScrollingDeltas) {
        reset();
        return event;
    }
    NSView *view = viewport(event);
    if (!view || (event.modifierFlags & (NSEventModifierFlagControl | NSEventModifierFlagCommand | NSEventModifierFlagOption)) ||
        NSEvent.pressedMouseButtons) {
        if (rawPair) { rawPair = false; rawTime = -100; }
        motion.stopGlide();
        return event;
    }
    NSView *activeSurface = view.subviews.firstObject ?: view;
    if (touchView != activeSurface) observeTouches(activeSurface);
    if (document != event.window) {
        reset();
        document = event.window;
    }
    const double now = event.timestamp;

    NSRect bounds = view.bounds;
    if (bounds.size.width <= 0 || bounds.size.height <= 0) return event;
    NSPoint p = [view convertPoint:event.locationInWindow fromView:nil];
    double x = (p.x - NSMinX(bounds)) / NSWidth(bounds);
    double y = (p.y - NSMinY(bounds)) / NSHeight(bounds);
    if (!view.flipped) y = 1.0 - y;
    if (event.type == NSEventTypeGesture) {
        rawTouches(event, {sequence, 0, x, y, 0, 0, NSWidth(bounds), NSHeight(bounds)});
        return event;
    }
    NSEventPhase phase = event.phase;
    if (now >= rawTime && now-rawTime < 0.10 && (rawPair || !(phase & (NSEventPhaseBegan | NSEventPhaseMayBegin))))
        return nil; // The same physical movement can also produce a classified AppKit event.
    if (pinch) {
        if (phase & NSEventPhaseBegan) {
            if (motion.startedGlide >= 0 || (!tracking && (lastPinch < 0 || now-lastPinch > 0.75))) {
                motion.fresh();
                ++sequence;
            }
            motion.stopGlide();
            motion.pinchSum = 0;
        }
        lastPinch = now;
        if (event.magnification > -1) {
            double amount = motion.pinch(std::log1p(event.magnification), now);
            if (amount != 0)
                moveCamera({sequence, 2, x, y, amount, 0, NSWidth(bounds), NSHeight(bounds)});
        }
        if (phase & (NSEventPhaseEnded | NSEventPhaseCancelled)) {
            motion.pinchSum = 0;
            if (motion.kind == Motion::Kind::Zoom) {
                if (phase & NSEventPhaseCancelled) motion.stopGlide();
                else motion.release(now);
            }
        }
        return nil;
    }
    if (event.momentumPhase != NSEventPhaseNone) {
        if (!handled) return event;
        if (tracking && motion.kind == Motion::Kind::Slide) { motion.release(now); tracking = false; }
        return nil; // Use the same decay when system momentum is present or absent.
    }
    if (phase & NSEventPhaseMayBegin) {
        motion.fresh();
        lastPinch = -100;
        mayBegin = true;
        tracking = false;
        // Keep ownership of any late momentum from the preceding gesture.
        return event;
    }
    if (phase & (NSEventPhaseEnded | NSEventPhaseCancelled)) {
        if (tracking && motion.kind == Motion::Kind::Slide) {
            if (phase & NSEventPhaseCancelled) motion.stopGlide();
            else motion.release(now);
        }
        tracking = mayBegin = false;
        return handled ? nil : event;
    }
    if (!tracking || (phase & NSEventPhaseBegan)) {
        bool fromPinch = now >= lastPinch && now-lastPinch < 0.75;
        if (!mayBegin && !fromPinch && !tracking) { handled = false; return event; }
        if (mayBegin) ++sequence;
        mayBegin = false;
        tracking = true;
    }
    handled = true;
    double sign = event.directionInvertedFromDevice ? 1.0 : -1.0;
    double dx = sign * event.scrollingDeltaX, dy = sign * event.scrollingDeltaY;
    const bool pan = event.modifierFlags & NSEventModifierFlagShift;
    if (motion.slide(dx, dy, now, pan)) {
        moveCamera({sequence, pan ? 1 : 0, x, y, dx, dy, NSWidth(bounds), NSHeight(bounds)});
    }
    return nil;
}
namespace {
VALUE start(VALUE self) {
    if (!monitor) {
        observeTouches(renderer(NSApp.mainWindow.contentView));
        mainObserver = [NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidBecomeMainNotification object:nil
                queue:nil usingBlock:^(NSNotification *n) {
                    reset();
                    observeTouches(renderer(((NSWindow *)n.object).contentView));
                }];
        monitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskGesture | NSEventMaskScrollWheel | NSEventMaskMagnify |
                    NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown | NSEventMaskOtherMouseDown | NSEventMaskKeyDown
                                                       handler:^NSEvent *(NSEvent *e){ return BobonieTrackpadFilterEvent(e); }];
    }
    return monitor ? self : Qfalse;
}
VALUE stop(VALUE) {
    if (monitor) [NSEvent removeMonitor:monitor];
    if (mainObserver) [NSNotificationCenter.defaultCenter removeObserver:mainObserver];
    mainObserver = nil;
    observeTouches(nil);
    monitor = nil;
    document = nil;
    reset();
    return Qfalse;
}
VALUE take(VALUE) {
    if (pending.empty() && motion.startedGlide < 0) return Qfalse;
    if (!NSApp.active || !document || document != NSApp.mainWindow || document.attachedSheet || NSApp.modalWindow) {
        reset(); return Qfalse;
    }
    if (motion.advance(NSProcessInfo.processInfo.systemUptime, coastSample.dx, coastSample.dy))
        enqueue(coastSample);
    if (pending.empty()) return Qfalse;
    VALUE result = rb_ary_new();
    for (const auto &s : pending)
        rb_ary_push(result, rb_ary_new_from_args(8, ULONG2NUM(s.sequence), INT2NUM(s.mode),
                    rb_float_new(s.x), rb_float_new(s.y), rb_float_new(s.dx), rb_float_new(s.dy),
                    rb_float_new(s.width), rb_float_new(s.height)));
    pending.clear();
    return result;
}
}
extern "C" void Init_navigation_103() {
    VALUE ns = rb_define_module("Bobonie");
    VALUE api = rb_define_module_under(ns, "TrackpadNative");
    rb_define_singleton_method(api, "start", RUBY_METHOD_FUNC(start), 0);
    rb_define_singleton_method(api, "stop", RUBY_METHOD_FUNC(stop), 0);
    rb_define_singleton_method(api, "take", RUBY_METHOD_FUNC(take), 0);
}
