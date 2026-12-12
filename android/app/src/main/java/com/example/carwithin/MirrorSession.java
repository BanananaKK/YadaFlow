package com.example.carwithin;

import android.graphics.Canvas;
import android.graphics.Paint;

public final class MirrorSession {
    public interface Listener {
        void log(String message);
        void stats(String message);
        void finished();
        default void finished(String reason) { finished(); }
    }
    public interface FrameSource {
        boolean draw(Canvas canvas, Paint paint, int frame);
        default long freshFrames() { return -1; }
        default long captureStartedNs() { return 0; }
        default long readyNs() { return 0; }
        default boolean freshFrame() { return true; }
        default boolean hasFreshFrame() { return true; }
        default void submitted() {}
        default long maxReadyGapNs() { return 0; }
        default void close() {}
    }
    private final P2pController.Route route;
    private final StreamProfile profile;
    private final FrameSource source;
    private final Listener listener;
    private volatile boolean stopped;
    private volatile YadeaSession yadea;

    public MirrorSession(P2pController.Route route, StreamProfile profile, FrameSource source, Listener listener) {
        this.route = route;
        this.profile = profile;
        this.listener = listener;
        this.source = source != null ? source : (canvas, paint, frame) -> {
            TestPattern.draw(canvas, paint, frame, profile.fps(), profile.width(), profile.height());
            return true;
        };
    }

    public void stop() {
        stopped = true;
        YadeaSession session = yadea;
        if (session != null) session.stop();
    }

    public void run() {
        if (stopped) return;
        YadeaSession session = new YadeaSession(route, profile, source, listener);
        yadea = session;
        if (stopped) session.stop();
        try {
            session.run();
        } finally {
            yadea = null;
        }
    }
}
