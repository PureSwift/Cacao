//
//  session_lock.c
//  Cacao
//

#include "CacaoWayland.h"

#if defined(__linux__)

#include <stdlib.h>
#include <string.h>
#include <wayland-client.h>
#include "protocol/ext-session-lock-v1-client-protocol.h"
#include "protocol/ext-session-lock-v1-protocol.c"

/// A screen: its number is the registry's name for it.
struct cacao_lock_output {
    struct wl_list link;
    uint32_t name;
    struct wl_output *output;
};

struct CacaoWaylandSessionLock {
    struct wl_display *display;
    struct wl_event_queue *queue;
    struct wl_registry *registry;
    struct ext_session_lock_manager_v1 *manager;
    /// The lock asked for, until it's unlocked or let go of.
    struct ext_session_lock_v1 *lock;
    CacaoSessionLockState state;
    /// The screens, in the order they came.
    struct wl_list outputs; // struct cacao_lock_output.link
};

struct CacaoWaylandLockSurface {
    CacaoWaylandSessionLock *lock;
    struct ext_session_lock_surface_v1 *lock_surface;
    CacaoLockConfigureCallback configure;
    void *context;
    bool configured;
};

// MARK: Lock

static void lock_locked(void *data, struct ext_session_lock_v1 *lock) {
    CacaoWaylandSessionLock *session = data;
    session->state = CacaoSessionLockStateLocked;
}

static void lock_finished(void *data, struct ext_session_lock_v1 *lock) {
    CacaoWaylandSessionLock *session = data;
    session->state = CacaoSessionLockStateFinished;
}

static const struct ext_session_lock_v1_listener lock_listener = {
    .locked = lock_locked,
    .finished = lock_finished,
};

// MARK: Lock surface

static void lock_surface_configure(void *data, struct ext_session_lock_surface_v1 *lock_surface,
                                   uint32_t serial, uint32_t width, uint32_t height) {
    CacaoWaylandLockSurface *surface = data;
    // Acknowledged first, so the commit that follows the new size applies it.
    ext_session_lock_surface_v1_ack_configure(lock_surface, serial);
    surface->configured = true;
    if (surface->configure) {
        surface->configure(surface->context, width, height);
    }
}

static const struct ext_session_lock_surface_v1_listener lock_surface_listener = {
    .configure = lock_surface_configure,
};

// MARK: Registry

static void registry_global(void *data, struct wl_registry *registry, uint32_t name, const char *interface, uint32_t version) {
    CacaoWaylandSessionLock *session = data;
    if (strcmp(interface, ext_session_lock_manager_v1_interface.name) == 0 && !session->manager) {
        session->manager = wl_registry_bind(registry, name, &ext_session_lock_manager_v1_interface, 1);
    } else if (strcmp(interface, wl_output_interface.name) == 0) {
        // Bound only to name it to the compositor: what it says of itself
        // isn't listened to.
        struct cacao_lock_output *output = calloc(1, sizeof(*output));
        output->name = name;
        output->output = wl_registry_bind(registry, name, &wl_output_interface, version < 3 ? version : 3);
        wl_list_insert(session->outputs.prev, &output->link);
    }
}

static void output_free(struct cacao_lock_output *output) {
    wl_list_remove(&output->link);
    if (wl_output_get_version(output->output) >= WL_OUTPUT_RELEASE_SINCE_VERSION) wl_output_release(output->output);
    else wl_output_destroy(output->output);
    free(output);
}

static void registry_global_remove(void *data, struct wl_registry *registry, uint32_t name) {
    CacaoWaylandSessionLock *session = data;
    struct cacao_lock_output *output, *next;
    wl_list_for_each_safe(output, next, &session->outputs, link) {
        if (output->name == name) {
            output_free(output);
        }
    }
}

static const struct wl_registry_listener registry_listener = {
    .global = registry_global,
    .global_remove = registry_global_remove,
};

// MARK: API

CacaoWaylandSessionLock *cacao_wayland_session_lock_create(void *display) {
    if (!display) {
        return NULL;
    }
    CacaoWaylandSessionLock *session = calloc(1, sizeof(CacaoWaylandSessionLock));
    session->display = display;
    wl_list_init(&session->outputs);
    session->queue = wl_display_create_queue(session->display);
    // The registry, and everything made from it, sends its events to our
    // queue, which SDL doesn't dispatch.
    struct wl_display *wrapper = wl_proxy_create_wrapper(session->display);
    wl_proxy_set_queue((struct wl_proxy *)wrapper, session->queue);
    session->registry = wl_display_get_registry(wrapper);
    wl_proxy_wrapper_destroy(wrapper);
    wl_registry_add_listener(session->registry, &registry_listener, session);
    wl_display_roundtrip_queue(session->display, session->queue);
    if (!session->manager) {
        cacao_wayland_session_lock_destroy(session);
        return NULL;
    }
    return session;
}

uint32_t cacao_wayland_session_lock_output_count(CacaoWaylandSessionLock *session) {
    return session ? (uint32_t)wl_list_length(&session->outputs) : 0;
}

uint32_t cacao_wayland_session_lock_output_at(CacaoWaylandSessionLock *session, uint32_t index) {
    if (!session) {
        return 0;
    }
    struct cacao_lock_output *output;
    wl_list_for_each(output, &session->outputs, link) {
        if (index-- == 0) {
            return output->name;
        }
    }
    return 0;
}

CacaoSessionLockState cacao_wayland_session_lock_state(CacaoWaylandSessionLock *session) {
    return session ? session->state : CacaoSessionLockStateUnlocked;
}

void cacao_wayland_session_lock_lock(CacaoWaylandSessionLock *session) {
    if (!session || session->lock) {
        return;
    }
    session->state = CacaoSessionLockStateWaiting;
    session->lock = ext_session_lock_manager_v1_lock(session->manager);
    ext_session_lock_v1_add_listener(session->lock, &lock_listener, session);
    wl_display_flush(session->display);
}

void cacao_wayland_session_lock_unlock(CacaoWaylandSessionLock *session) {
    if (!session || !session->lock) {
        return;
    }
    // The compositor's answer may be waiting to be read.
    wl_display_roundtrip_queue(session->display, session->queue);
    if (session->state == CacaoSessionLockStateLocked) {
        ext_session_lock_v1_unlock_and_destroy(session->lock);
    } else {
        // Never locked, or refused: there's nothing to unlock.
        ext_session_lock_v1_destroy(session->lock);
    }
    session->lock = NULL;
    session->state = CacaoSessionLockStateUnlocked;
    // The session is unlocked once the compositor has heard, which is
    // before whoever asked goes on to exit.
    wl_display_roundtrip_queue(session->display, session->queue);
}

CacaoWaylandLockSurface *cacao_wayland_lock_surface_create(
    CacaoWaylandSessionLock *session,
    void *wl_surface,
    uint32_t output_name,
    CacaoLockConfigureCallback configure,
    void *context) {
    if (!session || !session->lock || !wl_surface || session->state == CacaoSessionLockStateFinished) {
        return NULL;
    }
    // The screen asked for, or the first.
    struct wl_output *wl_output = NULL;
    struct cacao_lock_output *output;
    wl_list_for_each(output, &session->outputs, link) {
        if (output->name == output_name || (output_name == 0 && !wl_output)) {
            wl_output = output->output;
        }
    }
    if (!wl_output) {
        return NULL;
    }
    CacaoWaylandLockSurface *surface = calloc(1, sizeof(CacaoWaylandLockSurface));
    surface->lock = session;
    surface->configure = configure;
    surface->context = context;
    surface->lock_surface = ext_session_lock_v1_get_lock_surface(session->lock, wl_surface, wl_output);
    ext_session_lock_surface_v1_add_listener(surface->lock_surface, &lock_surface_listener, surface);
    // The compositor sizes it without being asked.
    for (int attempt = 0; attempt < 8 && !surface->configured && session->state != CacaoSessionLockStateFinished; attempt++) {
        if (wl_display_roundtrip_queue(session->display, session->queue) < 0) {
            break;
        }
    }
    if (!surface->configured || session->state == CacaoSessionLockStateFinished) {
        cacao_wayland_lock_surface_destroy(surface);
        return NULL;
    }
    return surface;
}

void cacao_wayland_session_lock_dispatch(CacaoWaylandSessionLock *session) {
    if (session) {
        wl_display_dispatch_queue_pending(session->display, session->queue);
    }
}

void cacao_wayland_lock_surface_destroy(CacaoWaylandLockSurface *surface) {
    if (!surface) {
        return;
    }
    if (surface->lock_surface) {
        ext_session_lock_surface_v1_destroy(surface->lock_surface);
    }
    wl_display_flush(surface->lock->display);
    free(surface);
}

void cacao_wayland_session_lock_destroy(CacaoWaylandSessionLock *session) {
    if (!session) {
        return;
    }
    // A lock that's held stays held: the compositor keeps the session
    // locked when its lock screen goes away without unlocking.
    if (session->lock && session->state != CacaoSessionLockStateLocked) {
        ext_session_lock_v1_destroy(session->lock);
    }
    if (session->manager) {
        ext_session_lock_manager_v1_destroy(session->manager);
    }
    struct cacao_lock_output *output, *next;
    wl_list_for_each_safe(output, next, &session->outputs, link) {
        output_free(output);
    }
    if (session->registry) wl_registry_destroy(session->registry);
    wl_display_flush(session->display);
    // A held lock's proxy goes with its queue.
    if (session->lock && session->state == CacaoSessionLockStateLocked) {
        wl_proxy_destroy((struct wl_proxy *)session->lock);
    }
    wl_event_queue_destroy(session->queue);
    free(session);
}

#else

CacaoWaylandSessionLock *cacao_wayland_session_lock_create(void *display) { return NULL; }

uint32_t cacao_wayland_session_lock_output_count(CacaoWaylandSessionLock *lock) { return 0; }

uint32_t cacao_wayland_session_lock_output_at(CacaoWaylandSessionLock *lock, uint32_t index) { return 0; }

CacaoSessionLockState cacao_wayland_session_lock_state(CacaoWaylandSessionLock *lock) { return CacaoSessionLockStateUnlocked; }

void cacao_wayland_session_lock_lock(CacaoWaylandSessionLock *lock) { }

void cacao_wayland_session_lock_unlock(CacaoWaylandSessionLock *lock) { }

CacaoWaylandLockSurface *cacao_wayland_lock_surface_create(
    CacaoWaylandSessionLock *lock, void *surface, uint32_t output,
    CacaoLockConfigureCallback configure, void *context) {
    return NULL;
}

void cacao_wayland_session_lock_dispatch(CacaoWaylandSessionLock *lock) { }

void cacao_wayland_lock_surface_destroy(CacaoWaylandLockSurface *surface) { }

void cacao_wayland_session_lock_destroy(CacaoWaylandSessionLock *lock) { }

#endif
