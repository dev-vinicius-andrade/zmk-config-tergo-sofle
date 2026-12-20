/*
 * SPDX-License-Identifier: MIT
 */

#include <zephyr/kernel.h>
#include <zmk/ble.h>
#include <zmk/event_manager.h>
#include <zmk/events/position_state_changed.h>

#include "side_map.h"

/* Used until a key press tells us the real side. Slot 0 first. */
#define DEFAULT_SIDES "RL"

static char learned[ZMK_SPLIT_BLE_PERIPHERAL_COUNT];

/* Sofle key positions: three rows of 12 (6 left + 6 right), a bottom row of 14
 * (36-42 left incl. its encoder, 43-49 right incl. its encoder) and a thumb row of
 * 10 (50-54 left, 55-59 right). */
static char side_of_position(uint32_t pos) {
    if (pos < 36) {
        return (pos % 12) < 6 ? 'L' : 'R';
    }
    if (pos < 50) {
        return pos <= 42 ? 'L' : 'R';
    }
    return pos <= 54 ? 'L' : 'R';
}

char zmk_dongle_side_char(uint8_t source) {
    if (source < ZMK_SPLIT_BLE_PERIPHERAL_COUNT && learned[source]) {
        return learned[source];
    }
    return source < sizeof(DEFAULT_SIDES) - 1 ? DEFAULT_SIDES[source] : '?';
}

static int side_map_listener(const zmk_event_t *eh) {
    const struct zmk_position_state_changed *ev = as_zmk_position_state_changed(eh);

    if (ev && ev->source != ZMK_POSITION_STATE_CHANGE_SOURCE_LOCAL &&
        ev->source < ZMK_SPLIT_BLE_PERIPHERAL_COUNT) {
        learned[ev->source] = side_of_position(ev->position);
    }
    return ZMK_EV_EVENT_BUBBLE;
}

ZMK_LISTENER(dongle_side_map, side_map_listener);
ZMK_SUBSCRIPTION(dongle_side_map, zmk_position_state_changed);
