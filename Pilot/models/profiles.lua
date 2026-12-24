-- The first profile is the default. Legacy names identify the same weights in old saves.
return {
    {
        name = 'Obelisk 1.0',
        legacy_name = 'u320k',
        adapter = 'models/balatronet',
        engine = 'models/cest',
        weights = 'weights/obelisk-1.0.bin',
        options = { step = 320000 },
    },
}
