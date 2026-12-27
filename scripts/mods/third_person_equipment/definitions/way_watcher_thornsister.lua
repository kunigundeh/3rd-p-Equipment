local tisch = {
    ["units/beings/player/way_watcher_thornsister/third_person_base/chr_third_person_mesh"] = {
        trinket = {
            offset = {
                0.1,
                0.13,
                0.08
            },
            angle = {
                1.5,
                0,
                0
            },
            attachement_nodes = {
                {
                    source = "j_spine2",
                    target = 0
                }
            }
        },
        ww_2h_sword = {
            right = {
                offset = {
                    0,
                    0,
                    0
                },
                angle = {
                    0,
                    0,
                    0
                },
                scale = 1
            }
        },
        we_javelin = {
            right = {
                offset = {
                    0,
                    0,
                    0
                },
                angle = {
                    0,
                    0,
                    0
                },
                scale = 1
            },
            left = {
                offset = {
                    0,
                    0,
                    -0.18099999427795
                },
                angle = {
                    0,
                    0,
                    0
                },
                scale = 0.8
            }
        },
        we_life_staff = {
            left = {
                offset = {
                    0,
                    0,
                    0
                },
                angle = {
                    0,
                    0,
                    0
                },
                scale = 1,
                attachement_nodes = {
                    {
                        source = "a_unwielded_polearm",
                        target = 0
                    }
                }
            }
        }
    }
}

return tisch
