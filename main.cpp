#include <iostream>
#include <memory>
#include <string>
#include <cstdlib>
#include <SDL2/SDL.h>
#include "VtopCPU.h"
#include "verilated.h"
#include "AXI4_Lite_CPP_FSM.h"

constexpr int WIDTH = 320, HEIGHT = 200;

int main(int argc, char **argv) {
    bool headless = false;
    uint64_t max_cycles = 0, max_frames = 0, clock_hz = 50000000;
    std::string screenshot;
    std::string rom = "doomgeneric/doomgeneric/doom.bin";
    for (int i = 1; i < argc; ++i) {
        std::string arg = argv[i];
        if (arg == "--headless") headless = true;
        else if (i + 1 < argc && arg == "--max-cycles") max_cycles = std::stoull(argv[++i]);
        else if (i + 1 < argc && arg == "--frames") max_frames = std::stoull(argv[++i]);
        else if (i + 1 < argc && arg == "--clock-hz") clock_hz = std::stoull(argv[++i]);
        else if (i + 1 < argc && arg == "--rom") rom = argv[++i];
        else if (i + 1 < argc && arg == "--screenshot") screenshot = argv[++i];
        else { std::cerr << "Usage: " << argv[0] << " [--headless] [--frames N] [--max-cycles N] [--clock-hz N (0=wall time)] [--screenshot file.bmp] [--rom file.bin]\n"; return 1; }
    }
    auto context = std::make_unique<VerilatedContext>();
    context->commandArgs(argc, argv);
    auto cpu = std::make_unique<VtopCPU>(context.get());
    AXI4_Lite_Slave memory(*cpu);
    if (!memory.load_binary(rom, 0) ||
        !memory.load_binary("DOOM1.WAD", 0x13000000)) return 1;
    if (SDL_Init(SDL_INIT_TIMER | (headless ? 0 : SDL_INIT_VIDEO)) < 0) {
        std::cerr << SDL_GetError() << '\n'; return 1;
    }
    SDL_Window *window = nullptr;
    SDL_Renderer *renderer = nullptr;
    SDL_Texture *texture = nullptr;
    if (!headless) {
        window = SDL_CreateWindow("DOOM RISC-V Virtual SoC", SDL_WINDOWPOS_CENTERED,
                                  SDL_WINDOWPOS_CENTERED, WIDTH*2, HEIGHT*2, 0);
        if (window) renderer = SDL_CreateRenderer(window, -1, SDL_RENDERER_ACCELERATED);
        if (window && !renderer) renderer = SDL_CreateRenderer(window, -1, SDL_RENDERER_SOFTWARE);
        if (renderer) texture = SDL_CreateTexture(renderer, SDL_PIXELFORMAT_ARGB8888,
                                                  SDL_TEXTUREACCESS_STREAMING, WIDTH, HEIGHT);
        if (!texture) { std::cerr << "SDL setup: " << SDL_GetError() << '\n'; SDL_Quit(); return 1; }
    }
    cpu->clk = 0;
    cpu->rst_n = 0;
    cpu->eval();
    uint32_t instruction = 0x13;
    uint64_t cycles = 0, frames = 0;
    bool running = true;
    int result = 0;
    while (running && !context->gotFinish()) {
        // Settle the falling edge and next inputs together; sample before rising.
        cpu->clk = 0;
        cpu->rst_n = cycles > 2;
        cpu->instrData = instruction;
        cpu->eval();
        // instrAddr predicts the next fetch; preserve its pre-edge value.
        uint32_t address = cpu->instrAddr;
        auto request = memory.sample_axi();
        cpu->clk = 1;
        cpu->eval();
        instruction = memory.fetch_instruction(address);
        // Timer is observable only on an accepted read of its register.
        if (request.ar && (request.araddr & ~3u) == 0x30000004)
            memory.mmio_timer_ticks = clock_hz ? cycles * 1000 / clock_hz : SDL_GetTicks();
        memory.eval_axi(request);
        ++cycles;
        if (memory.bus_error || memory.guest_exited) {
            std::cerr << "[STOP] PC=0x" << std::hex << address << " guest status=" << std::dec << memory.guest_status << '\n';
            result = memory.bus_error || memory.guest_status ? 1 : 0;
            break;
        }
        if (cycles % 50000 == 0 && !headless) {
            SDL_Event event;
            while (SDL_PollEvent(&event)) if (event.type == SDL_QUIT) running = false;
            const Uint8 *keys = SDL_GetKeyboardState(nullptr);
            memory.mmio_keyboard_state = keys[SDL_SCANCODE_UP] | (keys[SDL_SCANCODE_DOWN] << 1)
                | (keys[SDL_SCANCODE_LEFT] << 2) | (keys[SDL_SCANCODE_RIGHT] << 3)
                | ((keys[SDL_SCANCODE_LCTRL] || keys[SDL_SCANCODE_RCTRL]) << 4)
                | (keys[SDL_SCANCODE_SPACE] << 5) | (keys[SDL_SCANCODE_RETURN] << 6)
                | (keys[SDL_SCANCODE_ESCAPE] << 7);
        }
        if (memory.mmio_swap_frame) {
            ++frames;
            if (texture) {
                SDL_UpdateTexture(texture, nullptr, memory.vram.data(), WIDTH * 4);
                SDL_RenderClear(renderer);
                SDL_RenderCopy(renderer, texture, nullptr, nullptr);
                SDL_RenderPresent(renderer);
            }
            memory.mmio_swap_frame = false;
            if (frames == 1 || frames % 100 == 0)
                std::cout << "[FRAME] " << std::dec << frames << " at cycle " << cycles << std::endl;
            if (max_frames && frames >= max_frames) break;
        }
        if (max_cycles && cycles >= max_cycles) { result = max_frames && frames < max_frames ? 2 : 0; break; }
        if (cycles % 100000000 == 0)
            std::cout << "[CPU] cycles=" << std::dec << cycles << " PC=0x" << std::hex << cpu->instrAddr << std::endl;
    }
    if (!screenshot.empty() && frames) {
        SDL_Surface *surface = SDL_CreateRGBSurfaceWithFormatFrom(memory.vram.data(), WIDTH, HEIGHT,
                                                                 32, WIDTH * 4, SDL_PIXELFORMAT_ARGB8888);
        if (!surface || SDL_SaveBMP(surface, screenshot.c_str()) != 0) result = 1;
        SDL_FreeSurface(surface);
    }
    std::cout << "[DONE] cycles=" << std::dec << cycles << " frames=" << frames << '\n';
    SDL_DestroyTexture(texture);
    SDL_DestroyRenderer(renderer);
    SDL_DestroyWindow(window);
    SDL_Quit();
    cpu->final();
    return result;
}
