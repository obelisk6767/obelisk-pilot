// Native test host for the macOS launcher. Check that dyld actually loaded the library.
#include <assert.h>
#include <copyfile.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

int main(void) {
    const char *loader = getenv("DYLD_INSERT_LIBRARIES");
    const char *mods = getenv("LOVELY_MOD_DIR");
    assert(loader && dlopen(loader, RTLD_NOLOAD | RTLD_LAZY));
    assert(mods && *mods);

    FILE *marker = fopen("mods.txt", "w");
    assert(marker && fputs(mods, marker) >= 0 && fclose(marker) == 0);
    int input = open("input.log", O_RDONLY);
    assert(chdir(mods) == 0);
    assert(access("Pilot/lovely.toml", R_OK) == 0);
    assert(access("Pilot/bootstrap.lua", R_OK) == 0);
    struct stat weights;
    assert(stat("Pilot/weights/obelisk-1.1.bin", &weights) == 0 && weights.st_size > 0);

    if (input >= 0) {
        assert(mkdir("lovely", 0700) == 0);
        assert(mkdir("lovely/log", 0700) == 0);
        int log = open("lovely/log/test.log", O_CREAT | O_WRONLY, 0600);
        assert(log >= 0 && fcopyfile(input, log, NULL, COPYFILE_DATA) == 0);
        close(log);
        close(input);
    }
    int status = atoi(getenv("STUB_EXIT"));
    if (status == SIGTERM) raise(SIGTERM);
    return status;
}
