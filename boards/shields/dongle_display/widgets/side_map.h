/*
 * Which half is behind each split slot?
 *
 * Slots are numbered by connection order, not by side, so the display cannot assume
 * "slot 0 = left". This learns the side from the first key press reported by each
 * slot (the Sofle position layout is fixed) and falls back to DEFAULT_SIDES until then.
 *
 * SPDX-License-Identifier: MIT
 */

#pragma once

#include <stdint.h>

/** 'L' or 'R' for the half behind this split slot. */
char zmk_dongle_side_char(uint8_t source);
