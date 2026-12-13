/*
 * Check Linux signal return with live LoongArch LBT flags.
 * SPDX-License-Identifier: GPL-2.0-or-later
 */
#include <signal.h>
#include <stdio.h>
#include <sys/auxv.h>
#include <asm/hwcap.h>

#ifndef HWCAP_LOONGARCH_LBT_ARM
#define HWCAP_LOONGARCH_LBT_ARM (1 << 11)
#endif

static volatile sig_atomic_t replacement;
static volatile sig_atomic_t observed;

/* Use fixed encodings for assemblers without LBT mnemonics. */
static void set_flags(unsigned int flags)
{
    register unsigned long value asm("t0") = (unsigned long)flags << 28;

    asm volatile(".word 0x005ce46c" : : "r"(value)); /* armmtflag $t0, 0x39 */
}

static unsigned int get_flags(void)
{
    register unsigned long value asm("t0");

    asm volatile(".word 0x005ce44c" : "=r"(value)); /* armmfflag $t0, 0x39 */
    return (value >> 28) & 15;
}

static void overwrite_flags(int sig)
{
    set_flags(replacement);
    observed = get_flags();
}

int main(void)
{
    struct sigaction action = { .sa_handler = overwrite_flags };
    sigset_t signals;

    if (!(getauxval(AT_HWCAP) & HWCAP_LOONGARCH_LBT_ARM)) {
        return 77;
    }
    sigemptyset(&action.sa_mask);
    sigemptyset(&signals);
    sigaddset(&signals, SIGUSR1);
    if (sigaction(SIGUSR1, &action, NULL) ||
        sigprocmask(SIG_UNBLOCK, &signals, NULL)) {
        perror("SIGUSR1");
        return 1;
    }

    for (int flags = 0; flags < 16; flags++) {
        unsigned int restored;

        replacement = flags ^ 15;
        observed = -1;
        set_flags(flags);
        if (raise(SIGUSR1)) {
            perror("raise");
            return 1;
        }
        restored = get_flags();
        if (observed != replacement || restored != flags) {
            fprintf(stderr, "NZCV %x: handler %x, restored %x\n",
                    flags, observed, restored);
            return 1;
        }
    }
    return 0;
}
