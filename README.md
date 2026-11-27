# DOOMSoC Virtual

Built a virtual SoC around a custom RISC-V RV32IM processor using Verilator, porting the classic game DOOM (1993) to execute directly on the simulated RTL with a bare-metal C runtime. Developed a C++ AXI4-Lite memory and peripheral model with memory-mapped keyboard input, timer, UART output, and a 320×200 framebuffer rendered through SDL2.

Runs on a laptop without an FPGA. The processor also supports Zicsr; the DOOM port uses RV32IM.

## Screenshots

![DOOM title screen running on the simulated RISC-V processor](docs/images/doom-title.png)

![DOOM gameplay running on the simulated RISC-V processor](docs/images/doom-gameplay.png)

## Run

Requires Verilator, a C++ compiler, SDL2 development libraries, the RISC-V bare-metal GCC toolchain, and picolibc. Place a legally obtained compatible `DOOM1.WAD` in the project directory; game data is not included.

```sh
make
./obj_dir/VtopCPU
```

Controls: arrow keys move/turn, Ctrl fires, Space uses, Enter selects, and Escape opens the menu. Audio and persistent saves are not implemented.

## License

Original project code is licensed under the **GNU General Public License v2.0 or later**. See [LICENSE](LICENSE). Third-party code retains its existing copyright notices and license terms; see [THIRD_PARTY_NOTICES.txt](THIRD_PARTY_NOTICES.txt).

Built with [doomgeneric](https://github.com/ozkl/doomgeneric), based on DOOM by id Software and contributions from the Chocolate Doom community. DOOM game data, artwork, names, and trademarks are not covered by this project's GPL license. The screenshots demonstrate the project and contain game artwork belonging to its respective rights holders. No ownership of that artwork or endorsement by id Software is claimed.
