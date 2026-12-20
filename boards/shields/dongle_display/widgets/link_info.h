/*
 * Link diagnostics for the dongle screen: half status, drop counters and the dongle's BLE MAC.
 *
 * SPDX-License-Identifier: MIT
 */

#pragma once

#include <lvgl.h>
#include <zephyr/kernel.h>

struct zmk_widget_link_info {
    sys_snode_t node;
    lv_obj_t *obj;
    lv_timer_t *timer;
    uint32_t tick;
};

int zmk_widget_link_info_init(struct zmk_widget_link_info *widget, lv_obj_t *parent);
lv_obj_t *zmk_widget_link_info_obj(struct zmk_widget_link_info *widget);
