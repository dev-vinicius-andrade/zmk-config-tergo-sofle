/*
 * Link diagnostics for the dongle screen.
 *
 * A small text block that alternates between two pages every few seconds:
 *   page 0: link state of each half, drops since boot, time since the last drop
 *   page 1: the dongle's BLE address
 *
 * Slot 0 is shown as "L" and slot 1 as "R". Slots are assigned in pairing order,
 * so if the labels look swapped on your hardware, swap SLOT_NAMES below.
 *
 * SPDX-License-Identifier: MIT
 */

#include <stdio.h>
#include <string.h>
#include <zephyr/kernel.h>
#include <zephyr/bluetooth/bluetooth.h>
#include <zephyr/bluetooth/addr.h>

#include <zephyr/logging/log.h>
LOG_MODULE_DECLARE(zmk, CONFIG_ZMK_LOG_LEVEL);

#include <zmk/ble.h>
#if IS_ENABLED(CONFIG_ZMK_SPLIT_BLE)
#include <zmk/split/bluetooth/central.h>
#endif

#include "link_info.h"

#define SLOT_NAMES "LR"
#define SLOTS (ZMK_SPLIT_BLE_PERIPHERAL_COUNT < 2 ? ZMK_SPLIT_BLE_PERIPHERAL_COUNT : 2)
#define PAGE_SECONDS 4
#define TICK_MS 1000

static void format_age(char *out, size_t len, int64_t since_ms) {
    if (since_ms == 0) {
        snprintf(out, len, "--");
        return;
    }
    int64_t s = (k_uptime_get() - since_ms) / 1000;
    if (s < 60) {
        snprintf(out, len, "%ds", (int)s);
    } else if (s < 3600) {
        snprintf(out, len, "%dm", (int)(s / 60));
    } else {
        snprintf(out, len, "%dh", (int)(s / 3600));
    }
}

static void render_links(char *text, size_t len) {
#if IS_ENABLED(CONFIG_ZMK_SPLIT_BLE)
    char state[24] = "";
    char drops[24] = "";
    uint32_t total = 0;
    int64_t last = 0;

    for (int i = 0; i < SLOTS; i++) {
        char st[10];
        snprintf(st, sizeof(st), "%c:%s%s", SLOT_NAMES[i],
                 zmk_split_bt_central_is_connected(i) ? "OK" : "--", i + 1 < SLOTS ? " " : "");
        strncat(state, st, sizeof(state) - strlen(state) - 1);

        char dr[10];
        snprintf(dr, sizeof(dr), "%u%s", zmk_split_bt_central_drop_count(i), i + 1 < SLOTS ? "/" : "");
        strncat(drops, dr, sizeof(drops) - strlen(drops) - 1);

        total += zmk_split_bt_central_drop_count(i);
        int64_t d = zmk_split_bt_central_last_drop_uptime(i);
        if (d > last) {
            last = d;
        }
    }

    char age[10];
    format_age(age, sizeof(age), total ? last : 0);
    snprintf(text, len, "%s\nDROP %s\nLAST %s", state, drops, age);
#else
    snprintf(text, len, "no split");
#endif
}

static void render_mac(char *text, size_t len) {
    bt_addr_le_t addrs[CONFIG_BT_ID_MAX];
    size_t count = ARRAY_SIZE(addrs);

    bt_id_get(addrs, &count);
    if (count == 0) {
        snprintf(text, len, "MAC\n--\n--");
        return;
    }

    const uint8_t *v = addrs[0].a.val; // little endian: v[5] is the first byte shown
    snprintf(text, len, "BLE MAC\n%02X%02X%02X\n%02X%02X%02X", v[5], v[4], v[3], v[2], v[1], v[0]);
}

static void link_info_refresh(struct zmk_widget_link_info *widget) {
    char text[64];

    if ((widget->tick / PAGE_SECONDS) % 2 == 0) {
        render_links(text, sizeof(text));
    } else {
        render_mac(text, sizeof(text));
    }
    lv_label_set_text(widget->obj, text);
}

static void link_info_timer_cb(lv_timer_t *timer) {
    struct zmk_widget_link_info *widget = timer->user_data;

    widget->tick++;
    link_info_refresh(widget);
}

int zmk_widget_link_info_init(struct zmk_widget_link_info *widget, lv_obj_t *parent) {
    widget->obj = lv_label_create(parent);
    lv_obj_set_style_text_align(widget->obj, LV_TEXT_ALIGN_RIGHT, LV_PART_MAIN);
    lv_obj_set_style_text_letter_space(widget->obj, 0, LV_PART_MAIN);
    widget->tick = 0;

    link_info_refresh(widget);
    widget->timer = lv_timer_create(link_info_timer_cb, TICK_MS, widget);

    return 0;
}

lv_obj_t *zmk_widget_link_info_obj(struct zmk_widget_link_info *widget) {
    return widget->obj;
}
