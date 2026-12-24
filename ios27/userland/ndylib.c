/* n.dylib (S8+): nothing. A program started with an inserted library has pointer authentication off, and then dyld takes the
 * arm64 Metal plug-in (StarbiteMetal.bundle) into it: every app, extension and XPC service can draw with the GPU. */
int hakios_n_dylib = 1;
