#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
PICOLIBC=${PICOLIBC:-/usr/lib/picolibc/riscv64-unknown-elf}
LIBDIR="$PICOLIBC/lib/release/rv32im/ilp32"

echo "Compiling DOOM for RISC-V Bare Metal..."

# Added dummy.c, i_input.c, sha1.c, and w_file_stdc.c
DOOM_SRC="am_map.c doomdef.c doomstat.c dstrings.c d_event.c d_items.c d_iwad.c \
d_loop.c d_main.c d_mode.c d_net.c f_finale.c f_wipe.c g_game.c hu_lib.c \
hu_stuff.c info.c i_cdmus.c i_endoom.c i_joystick.c i_scale.c i_sound.c \
i_system.c i_timer.c i_video.c m_argv.c m_bbox.c m_cheat.c m_config.c \
m_controls.c m_fixed.c m_menu.c m_misc.c m_random.c p_ceilng.c p_doors.c \
p_enemy.c p_floor.c p_inter.c p_lights.c p_map.c p_maputl.c p_mobj.c \
p_plats.c p_pspr.c p_saveg.c p_setup.c p_sight.c p_spec.c p_switch.c \
p_telept.c p_tick.c p_user.c r_bsp.c r_data.c r_draw.c r_main.c r_plane.c \
r_segs.c r_sky.c r_things.c sounds.c statdump.c st_lib.c st_stuff.c s_sound.c \
tables.c v_video.c wi_stuff.c w_checksum.c w_file.c w_main.c w_wad.c z_zone.c \
doomgeneric.c doomgeneric_riscv.c syscalls.c dummy.c i_input.c sha1.c w_file_stdc.c"

# Use the CPU hardware M extension, including division and remainder.
riscv64-unknown-elf-gcc -march=rv32im -mabi=ilp32 -O2 -g -ffreestanding -fno-strict-aliasing -mstrict-align -msmall-data-limit=0 -mno-relax \
    -DDOOMGENERIC_RESX=320 -DDOOMGENERIC_RESY=200 \
    -nostartfiles -nostdlib -isystem "$PICOLIBC/include" \
    -T linker.ld crt0.S $DOOM_SRC \
    -Wl,-Map,doom.map -o doom.elf -L"$LIBDIR" -Wl,--start-group -lc -lm "$(riscv64-unknown-elf-gcc -march=rv32im -mabi=ilp32 -print-libgcc-file-name)" -Wl,--end-group

riscv64-unknown-elf-objcopy -O binary doom.elf doom.bin
riscv64-unknown-elf-objdump -d -M no-aliases doom.elf > doom.hex
if ! rg -q '\s(div|divu|rem|remu)\s' doom.hex; then
    echo "Expected hardware divide/remainder instructions in RV32IM guest" >&2
    exit 1
fi

echo "Build successful! Generated doom.elf, doom.bin, doom.hex"