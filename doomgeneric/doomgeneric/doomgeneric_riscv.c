#include <stddef.h>
#include "doomkeys.h"
#include "doomgeneric.h"
#include <stdint.h>

// =========================================================================
// HARDWARE MEMORY MAP
// =========================================================================
#define VRAM_BASE  0x20000000
#define MMIO_KEYS  0x30000000
#define MMIO_TIMER 0x30000004
#define MMIO_SWAP  0x30000008

// Hardware key bitmask (Matches what C++ pushes to 0x30000000)
#define HW_KEY_UP    0x01
#define HW_KEY_DOWN  0x02
#define HW_KEY_LEFT  0x04
#define HW_KEY_RIGHT 0x08
#define HW_KEY_FIRE  0x10 // Ctrl
#define HW_KEY_USE   0x20 // Space
#define HW_KEY_ENTER 0x40 // Enter
#define HW_KEY_ESC   0x80 // Escape

static uint32_t last_keys = 0;
static uint32_t pending_changes = 0;
static uint32_t current_keys_snapshot = 0;

// =========================================================================
// DOOMGENERIC IMPLEMENTATION
// =========================================================================

void DG_Init() {
    // Hardware setup is already handled by the C++ boot wrapper
}

void DG_SetWindowTitle(const char * title) {
    // Bare-metal has no window manager, ignore
}

uint32_t DG_GetTicksMs() {
    // Read the Linux host time injected into the SoC by C++
    return *(volatile uint32_t *)MMIO_TIMER;
}

void DG_SleepMs(uint32_t ms) {
    uint32_t start = DG_GetTicksMs();
    while (DG_GetTicksMs() - start < ms) {
        // Spin-wait at maximum CPU speed
    }
}

void DG_DrawFrame() {
    // doomgeneric outputs a 32-bit pixel buffer (XRGB8888)
    volatile uint32_t *vram = (volatile uint32_t *)VRAM_BASE;
    
    for (int i = 0; i < (DOOMGENERIC_RESX * DOOMGENERIC_RESY); i++) {
        vram[i] = DG_ScreenBuffer[i];
    }
    
    // Trigger the C++ hardware interconnect to push VRAM to the GPU
    *(volatile uint32_t *)MMIO_SWAP = 1;
}

int DG_GetKey(int* pressed, unsigned char* doomKey) {
    // If no keys are currently queued for processing, sample the hardware register
    if (pending_changes == 0) {
        uint32_t current_keys = *(volatile uint32_t *)MMIO_KEYS;
        pending_changes = current_keys ^ last_keys; // XOR isolates changed bits
        current_keys_snapshot = current_keys;
        last_keys = current_keys;
    }

    // If still no changes, return 0 (no events)
    if (pending_changes == 0) {
        return 0;
    }

    // Extract the lowest changed bit using fast bitwise math
    uint32_t bit = pending_changes & ~(pending_changes - 1); 
    pending_changes ^= bit; // Clear it from the queue

    // Determine if it was a press (1) or release (0)
    *pressed = (current_keys_snapshot & bit) ? 1 : 0;

    // Map hardware bit to DOOM internal keycode
    if      (bit == HW_KEY_UP)    *doomKey = KEY_UPARROW;
    else if (bit == HW_KEY_DOWN)  *doomKey = KEY_DOWNARROW;
    else if (bit == HW_KEY_LEFT)  *doomKey = KEY_LEFTARROW;
    else if (bit == HW_KEY_RIGHT) *doomKey = KEY_RIGHTARROW;
    else if (bit == HW_KEY_FIRE)  *doomKey = KEY_FIRE;
    else if (bit == HW_KEY_USE)   *doomKey = KEY_USE;
    else if (bit == HW_KEY_ENTER) *doomKey = KEY_ENTER;
    else if (bit == HW_KEY_ESC)   *doomKey = KEY_ESCAPE;
    else return 0;

    return 1;
}

int main(int argc, char **argv) {
    // Define dummy arguments since we have no command line
    char* dummy_argv[] = { "doom", "-iwad", "DOOM1.WAD", NULL };
    
    doomgeneric_Create(3, dummy_argv);

    while (1) {
        doomgeneric_Tick();
    }
    
    return 0;
}