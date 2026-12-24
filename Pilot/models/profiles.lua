-- The first profile is the default.
return {
    {
        name = 'Obelisk 1.0',
        adapter = 'models/balatronet',
        engine = 'models/cest',
        weights = 'weights/obelisk-1.0.bin',
        options = { step = 320000 },
    },
}
