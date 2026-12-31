// Two of the full-screen passes exist twice, because the code of the two biome moods (Old Halls, Golden Grove) costs time
// on every pixel even where both are off. The first of each pair (PLAIN_PASS: composite, composite2) is compiled without
// it and draws only while both moods are at zero; the second (MOOD_PASS: composite1, composite3) has it and draws only
// otherwise. The one that isn't wanted puts its triangle off the screen (PASS_IDLE, vertex shader). Both read the same
// pictures and write the same one: the first doesn't flip (flip.* in shaders.properties), the second does as usual.
// The Nether and the End have no moods and only the second pass, compiled with neither word.
// Include right after settings.glsl.
#if defined PLAIN_PASS || defined MOOD_PASS
    // the same cut-off as hallAmount() and groveK()
    #if OLD_HALLS > 0 && GOLDEN_GROVE > 0
        #define MOOD_ON (hHall > 0.0005 || hGrove > 0.0005)
    #elif OLD_HALLS > 0
        #define MOOD_ON (hHall > 0.0005)
    #elif GOLDEN_GROVE > 0
        #define MOOD_ON (hGrove > 0.0005)
    #else
        #define MOOD_ON false
    #endif
#endif
#ifdef PLAIN_PASS
    #define PASS_IDLE MOOD_ON
    // ("# define" with a space: Iris must not take these two for the menu options)
    #undef OLD_HALLS
    # define OLD_HALLS 0
    #undef GOLDEN_GROVE
    # define GOLDEN_GROVE 0
#elif defined MOOD_PASS
    #define PASS_IDLE !MOOD_ON
#else
    #define PASS_IDLE false
#endif
