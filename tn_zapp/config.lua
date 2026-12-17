Config = {
    Locale = 'en',

    Integrations = {
        Framework = 'auto',
        Inventory = 'auto',
        PhoneItem = 'phone',
    },

    Appearance = {
        Accent = '#E1AC10',
        Currency = '$',
    },

    Pricing = {
        CancellationPercent = 50,
        RouteFactor = 1.30,
        MaxTip = 10000,
        MinDriverRate = 1,
        MaxDriverRate = 1000,
    },

    Dispatch = {
        DriverRadius = 15000,
        RequestSeconds = 180,
        PickupSeconds = 900,
    },

    Categories = {
        { id = 'economy', rate = 2, seats = 2 },
        { id = 'comfort', rate = 3, seats = 2 },
        { id = 'xl', rate = 4, seats = 5 },
    },

    VehicleLabels = {},

    Places = {},
}
