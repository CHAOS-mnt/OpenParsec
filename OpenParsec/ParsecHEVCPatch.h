#pragma once

// Lets the Parsec SDK play H.265 from hosts that encode each picture as several slices. Safe to call more than once.
void parsec_hevc_patch_install(void);
