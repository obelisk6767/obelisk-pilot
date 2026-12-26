-- The first profile is the default.
return {
    {
        name = 'Obelisk 1.1',
        adapter = 'models/balatronet',
        engine = 'models/cest',
        weights = 'weights/obelisk-1.1.bin',
        options = { step = 500000 },
    },
}
