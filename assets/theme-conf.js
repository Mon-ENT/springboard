exports.conf = {
    overriding: [
        {
            parent: "theme-open-ent",
            child: "neoconnect",
            skins: ["default", "dyslexic"],
            bootstrapVersion: "ode-bootstrap-neo",
        },
        {
            parent: "panda",
            child: "oneconnect",
            skins: [
                "circus",
                "desert",
                "neutre",
                "ocean",
                "panda-food",
                "sparkly",
                "default",
            ],
            bootstrapVersion: "ode-bootstrap-one",
        },
    ],
};