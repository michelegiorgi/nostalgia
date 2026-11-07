// Shows how SDL sees the pads, the same way an SDL emulator's input plugin will.
//
//   clang Scripts/pads.c -o /tmp/pads $(/opt/homebrew/bin/sdl2-config --cflags --libs)
//   /tmp/pads        name, rest values, and the joystick index behind each gamepad button
//   /tmp/pads 20     then logs presses for 20 seconds, with the joystick number of each pad
//   /tmp/pads -r     sends three one-second rumble pulses to every pad
//
// Run it outside the sandbox: the sandbox hides the HID devices.
#include <SDL.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void describe(int index) {
    SDL_Joystick *joy = SDL_JoystickOpen(index);
    const char *serial = SDL_JoystickGetSerial(joy);
    printf("joy %d '%s' serial=%s buttons=%d axes=%d hats=%d rumble=%d\n", index, SDL_JoystickName(joy),
           serial ? serial : "?", SDL_JoystickNumButtons(joy), SDL_JoystickNumAxes(joy),
           SDL_JoystickNumHats(joy), SDL_JoystickHasRumble(joy));
    printf("  rest axes:");
    for (int a = 0; a < SDL_JoystickNumAxes(joy); a++) printf(" %d", SDL_JoystickGetAxis(joy, a));
    printf("  hat=%d  held:", SDL_JoystickGetHat(joy, 0));
    for (int b = 0; b < SDL_JoystickNumButtons(joy); b++)
        if (SDL_JoystickGetButton(joy, b)) printf(" button(%d)", b);
    printf("\n");
    if (!SDL_IsGameController(index)) return;
    SDL_GameController *pad = SDL_GameControllerOpen(index);
    for (int b = 0; b < SDL_CONTROLLER_BUTTON_MAX; b++) {
        SDL_GameControllerButtonBind bind = SDL_GameControllerGetBindForButton(pad, b);
        const char *name = SDL_GameControllerGetStringForButton(b);
        if (bind.bindType == SDL_CONTROLLER_BINDTYPE_BUTTON) printf("  %-14s button(%d)\n", name, bind.value.button);
        if (bind.bindType == SDL_CONTROLLER_BINDTYPE_HAT) printf("  %-14s hat(%d mask %d)\n", name, bind.value.hat.hat, bind.value.hat.hat_mask);
    }
    for (int a = 0; a < SDL_CONTROLLER_AXIS_MAX; a++) {
        SDL_GameControllerButtonBind bind = SDL_GameControllerGetBindForAxis(pad, a);
        if (bind.bindType == SDL_CONTROLLER_BINDTYPE_AXIS)
            printf("  %-14s axis(%d)\n", SDL_GameControllerGetStringForAxis(a), bind.value.axis);
    }
}

static void pump_for(Uint32 ms) {
    Uint32 end = SDL_GetTicks() + ms;
    while (SDL_GetTicks() < end) { SDL_PumpEvents(); SDL_Delay(10); }
}

int main(int argc, char **argv) {
    SDL_SetHint(SDL_HINT_JOYSTICK_ALLOW_BACKGROUND_EVENTS, "1");
    if (SDL_Init(SDL_INIT_JOYSTICK | SDL_INIT_GAMECONTROLLER) != 0) {
        fprintf(stderr, "SDL_Init: %s\n", SDL_GetError());
        return 1;
    }
    pump_for(1500);
    int count = SDL_NumJoysticks();
    printf("%d joystick(s)\n", count);

    if (argc > 1 && strcmp(argv[1], "-r") == 0) {
        for (int i = 0; i < count; i++) {
            SDL_Joystick *joy = SDL_JoystickOpen(i);
            for (int k = 0; k < 3; k++) {
                int result = SDL_JoystickRumble(joy, 0xFFFF, 0xFFFF, 1000);
                printf("joy %d pulse %d -> %d %s\n", i, k, result, result ? SDL_GetError() : "");
                fflush(stdout);
                pump_for(1600);
            }
        }
        return 0;
    }

    for (int i = 0; i < count; i++) describe(i);
    fflush(stdout);

    int seconds = argc > 1 ? atoi(argv[1]) : 0;
    Uint32 end = SDL_GetTicks() + (Uint32)seconds * 1000;
    SDL_Event event;
    while (SDL_GetTicks() < end) {
        while (SDL_PollEvent(&event)) {
            if (event.type == SDL_JOYBUTTONDOWN)
                printf("joy %d button(%d)\n", event.jbutton.which, event.jbutton.button);
            else if (event.type == SDL_JOYHATMOTION && event.jhat.value)
                printf("joy %d hat(%d) %d\n", event.jhat.which, event.jhat.hat, event.jhat.value);
            else if (event.type == SDL_JOYAXISMOTION && abs(event.jaxis.value) > 20000)
                printf("joy %d axis(%d) = %d\n", event.jaxis.which, event.jaxis.axis, event.jaxis.value);
            fflush(stdout);
        }
        SDL_Delay(5);
    }
    return 0;
}
