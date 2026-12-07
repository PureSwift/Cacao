//
//  status_item.c
//  Cacao
//
//  The Cacao desktop's status item protocol: makes a window the one that
//  opens under an app's status item in the menu bar, where the compositor
//  places it.
//

#include "CacaoWayland.h"

#if defined(__linux__)

#include <stdlib.h>
#include <string.h>
#include <wayland-client.h>
#include "protocol/cacao-status-item-unstable-v1-client-protocol.h"
#include "protocol/cacao-status-item-unstable-v1-protocol.c"

struct CacaoWaylandStatusItemManager {
    struct wl_display *display;
    struct zcacao_status_item_manager_v1 *manager;
};

struct CacaoWaylandStatusItemWindow {
    CacaoWaylandStatusItemManager *manager;
    struct zcacao_status_item_window_v1 *window;
    CacaoWaylandStatusItemDismissed dismissed;
    void *context;
};

// MARK: Registry

static void registry_global(void *data, struct wl_registry *registry, uint32_t name, const char *interface, uint32_t version) {
    CacaoWaylandStatusItemManager *manager = data;
    if (strcmp(interface, zcacao_status_item_manager_v1_interface.name) == 0 && !manager->manager) {
        manager->manager = wl_registry_bind(registry, name, &zcacao_status_item_manager_v1_interface, 1);
    }
}

static void registry_global_remove(void *data, struct wl_registry *registry, uint32_t name) { }

static const struct wl_registry_listener registry_listener = {
    .global = registry_global,
    .global_remove = registry_global_remove,
};

// MARK: Events

static void window_dismissed(void *data, struct zcacao_status_item_window_v1 *window) {
    CacaoWaylandStatusItemWindow *item = data;
    if (item->dismissed) {
        item->dismissed(item->context);
    }
}

static const struct zcacao_status_item_window_v1_listener window_listener = {
    .dismissed = window_dismissed,
};

// MARK: API

CacaoWaylandStatusItemManager *cacao_wayland_status_item_manager_create(void *display) {
    if (!display) {
        return NULL;
    }
    CacaoWaylandStatusItemManager *manager = calloc(1, sizeof(CacaoWaylandStatusItemManager));
    manager->display = display;
    // The registry's events go to a queue of our own, read here and now.
    struct wl_event_queue *queue = wl_display_create_queue(manager->display);
    struct wl_display *wrapper = wl_proxy_create_wrapper(manager->display);
    wl_proxy_set_queue((struct wl_proxy *)wrapper, queue);
    struct wl_registry *registry = wl_display_get_registry(wrapper);
    wl_proxy_wrapper_destroy(wrapper);
    wl_registry_add_listener(registry, &registry_listener, manager);
    wl_display_roundtrip_queue(manager->display, queue);
    wl_registry_destroy(registry);
    if (manager->manager) {
        // The windows' events come with the display's own, which whoever
        // owns the display reads on its thread, as SDL does.
        wl_proxy_set_queue((struct wl_proxy *)manager->manager, NULL);
    }
    wl_event_queue_destroy(queue);
    if (!manager->manager) {
        free(manager);
        return NULL;
    }
    return manager;
}

CacaoWaylandStatusItemWindow *cacao_wayland_status_item_window_create(CacaoWaylandStatusItemManager *manager, void *surface,
                                                                      int32_t x, int32_t y, int32_t width, int32_t height,
                                                                      CacaoWaylandStatusItemDismissed dismissed, void *context) {
    if (!manager || !surface) {
        return NULL;
    }
    CacaoWaylandStatusItemWindow *item = calloc(1, sizeof(CacaoWaylandStatusItemWindow));
    item->manager = manager;
    item->dismissed = dismissed;
    item->context = context;
    item->window = zcacao_status_item_manager_v1_get_window(manager->manager, surface, x, y, width, height);
    zcacao_status_item_window_v1_add_listener(item->window, &window_listener, item);
    wl_display_flush(manager->display);
    return item;
}

void cacao_wayland_status_item_window_set_anchor(CacaoWaylandStatusItemWindow *item,
                                                 int32_t x, int32_t y, int32_t width, int32_t height) {
    if (!item) {
        return;
    }
    zcacao_status_item_window_v1_set_anchor(item->window, x, y, width, height);
    wl_display_flush(item->manager->display);
}

void cacao_wayland_status_item_window_destroy(CacaoWaylandStatusItemWindow *item) {
    if (!item) {
        return;
    }
    zcacao_status_item_window_v1_destroy(item->window);
    wl_display_flush(item->manager->display);
    free(item);
}

void cacao_wayland_status_item_manager_destroy(CacaoWaylandStatusItemManager *manager) {
    if (!manager) {
        return;
    }
    zcacao_status_item_manager_v1_destroy(manager->manager);
    wl_display_flush(manager->display);
    free(manager);
}

#else

CacaoWaylandStatusItemManager *cacao_wayland_status_item_manager_create(void *display) {
    return NULL;
}

CacaoWaylandStatusItemWindow *cacao_wayland_status_item_window_create(CacaoWaylandStatusItemManager *manager, void *surface,
                                                                      int32_t x, int32_t y, int32_t width, int32_t height,
                                                                      CacaoWaylandStatusItemDismissed dismissed, void *context) {
    return NULL;
}

void cacao_wayland_status_item_window_set_anchor(CacaoWaylandStatusItemWindow *item,
                                                 int32_t x, int32_t y, int32_t width, int32_t height) { }

void cacao_wayland_status_item_window_destroy(CacaoWaylandStatusItemWindow *item) { }

void cacao_wayland_status_item_manager_destroy(CacaoWaylandStatusItemManager *manager) { }

#endif
