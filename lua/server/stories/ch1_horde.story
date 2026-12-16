{
  "id": "ch1_horde",
  "title": "Сквозь портал",
  "level": 1,
  "team": "horde",
  "map": 269,
  "scene": "ch1_horde",
  "extraScenes": [
    "ch1_horde_camp"
  ],
  "quest": 9100121,
  "reward": {
    "level": 4,
    "knowledge": 1.5
  },
  "start": "arrival",
  "allies": {
    "grosh": {
      "faction": 29,
      "npcflag": 2,
      "fight": true,
      "protect": true
    },
    "warrior": {
      "faction": 29,
      "fight": true
    }
  },
  "npcs": [
    {
      "tag": "grosh",
      "entry": 9100210,
      "desc": "Грош"
    },
    {
      "tag": "warrior",
      "entry": 9100211,
      "desc": "Воин Орды"
    }
  ],
  "guard": [
    9100210,
    9100215
  ],
  "points": [
    {
      "name": "arrive",
      "desc": "прибытие: сюда переносит портал А'дала, отсюда группа бежит вниз",
      "x": -2082.904,
      "y": 7126.041,
      "z": 34.53,
      "o": 6.24,
      "r": 6
    },
    {
      "name": "cp_defense",
      "desc": "поляна: тут группа держит первые волны",
      "x": -2025.3,
      "y": 7119.58,
      "z": 22.747,
      "o": 0,
      "r": 8
    },
    {
      "name": "site_hill",
      "desc": "место: сухой холм"
    },
    {
      "name": "site_water",
      "desc": "место: ручей"
    },
    {
      "name": "site_ruins",
      "desc": "место: руины"
    },
    {
      "name": "swamp",
      "desc": "откуда лезут кроколиски"
    },
    {
      "name": "north",
      "desc": "откуда идут люди, куда уходит Делейн"
    },
    {
      "name": "orgrim",
      "desc": "где появляется Оргрим"
    },
    {
      "name": "cp_camp",
      "desc": "воскрешение: лагерь"
    },
    {
      "name": "cp_boss",
      "desc": "лагерь: тут встречают Делейна",
      "x": -1966.16,
      "y": 7153.41,
      "z": 21.847,
      "o": 0,
      "r": 6
    }
  ],
  "stagePoint": {
    "defense": "cp_defense",
    "boss": "cp_boss",
    "finale": "orgrim"
  },
  "enemies": {
    "croc": {
      "entry": 9100212,
      "name": "Болотный кроколиск"
    },
    "h_scout": {
      "entry": 9100213,
      "name": "Разведчик Штормграда"
    },
    "h_archer": {
      "entry": 9100214,
      "name": "Лучник Штормграда",
      "abilities": [
        {
          "spell": 6660,
          "every": 3,
          "first": 1
        }
      ]
    },
    "h_delane": {
      "entry": 9100215,
      "name": "Капитан Маркус Делейн",
      "abilities": [
        {
          "spell": 72,
          "every": 10,
          "first": 4
        }
      ]
    }
  },
  "stages": [
    {
      "id": "arrival",
      "title": "Прибытие",
      "rules": [
        {
          "when": {
            "type": "home",
            "who": "grosh",
            "timeout": 30
          },
          "do": [
            {
              "type": "say",
              "who": "grosh",
              "text": "Посмотрите на это небо. Синее. Живое.",
              "delay": 1
            },
            {
              "type": "say",
              "who": "grosh",
              "text": "Дренор умирал у нас на глазах. Здесь всё растёт само.",
              "delay": 5
            },
            {
              "type": "say",
              "who": "grosh",
              "text": "Тише. В камышах кто-то есть.",
              "delay": 9
            },
            {
              "type": "stage",
              "id": "defense",
              "delay": 12
            }
          ]
        }
      ]
    },
    {
      "id": "defense",
      "title": "Первые волны",
      "rules": [
        {
          "when": {
            "type": "start"
          },
          "do": [
            {
              "type": "say",
              "who": "grosh",
              "text": "Даже здешние звери пробуют нас на зуб. К оружию!",
              "yell": true
            },
            {
              "type": "wave",
              "name": "w1",
              "units": [
                {
                  "enemy": "croc",
                  "count": 3
                }
              ],
              "from": "swamp",
              "march": true
            }
          ]
        },
        {
          "when": {
            "type": "wave_cleared",
            "wave": "w1"
          },
          "do": [
            {
              "type": "wave",
              "name": "w2",
              "units": [
                {
                  "enemy": "croc",
                  "count": 4
                }
              ],
              "from": "swamp",
              "march": true,
              "delay": 20
            }
          ]
        },
        {
          "when": {
            "type": "wave_cleared",
            "wave": "w2"
          },
          "do": [
            {
              "type": "say",
              "who": "grosh",
              "text": "Люди. Значит, этот мир уже занят.",
              "yell": true
            },
            {
              "type": "wave",
              "name": "w3",
              "units": [
                {
                  "enemy": "h_scout",
                  "count": 4
                },
                {
                  "enemy": "h_archer",
                  "count": 2
                }
              ],
              "from": "north",
              "march": true,
              "delay": 8
            }
          ]
        },
        {
          "when": {
            "type": "wave_cleared",
            "wave": "w3"
          },
          "do": [
            {
              "type": "say",
              "who": "grosh",
              "text": "Это были дозорные. Люди уже знают о нас."
            },
            {
              "type": "say",
              "who": "grosh",
              "text": "Нам нужен лагерь, пока не пришёл их вожак.",
              "delay": 4
            },
            {
              "type": "stage",
              "id": "camp_site",
              "delay": 8
            }
          ]
        }
      ]
    },
    {
      "id": "camp_site",
      "title": "Место для лагеря",
      "rules": [
        {
          "when": {
            "type": "start"
          },
          "do": [
            {
              "type": "say",
              "who": "grosh",
              "text": "Найдите место для лагеря: высоту, воду и укрытие.",
              "delay": 1
            }
          ]
        },
        {
          "when": {
            "type": "area",
            "point": "site_hill"
          },
          "do": [
            {
              "type": "credit",
              "entry": 9100233
            },
            {
              "type": "count",
              "counter": "sites"
            }
          ]
        },
        {
          "when": {
            "type": "area",
            "point": "site_water"
          },
          "do": [
            {
              "type": "credit",
              "entry": 9100234
            },
            {
              "type": "count",
              "counter": "sites"
            }
          ]
        },
        {
          "when": {
            "type": "area",
            "point": "site_ruins"
          },
          "do": [
            {
              "type": "credit",
              "entry": 9100235
            },
            {
              "type": "count",
              "counter": "sites"
            }
          ]
        },
        {
          "when": {
            "type": "counter",
            "counter": "sites",
            "n": 3
          },
          "do": [
            {
              "type": "say",
              "who": "grosh",
              "text": "Холм у воды, руины за спиной. Здесь и встанем.",
              "yell": true
            },
            {
              "type": "scene",
              "id": "ch1_horde_camp"
            },
            {
              "type": "stage",
              "id": "boss",
              "delay": 8
            }
          ]
        }
      ]
    },
    {
      "id": "boss",
      "title": "Капитан Делейн",
      "rules": [
        {
          "when": {
            "type": "start"
          },
          "do": [
            {
              "type": "wave",
              "name": "delane",
              "units": [
                {
                  "enemy": "h_delane",
                  "count": 1
                }
              ],
              "from": "north",
              "march": true
            },
            {
              "type": "floor",
              "who": "delane",
              "pct": 25
            },
            {
              "type": "say",
              "who": "delane",
              "text": "Значит, Хэлм не бредил. Вы и правда пришли из тумана.",
              "yell": true
            }
          ]
        },
        {
          "when": {
            "type": "health",
            "who": "delane",
            "pct": 60
          },
          "do": [
            {
              "type": "say",
              "who": "delane",
              "text": "Лучники, ко мне!",
              "yell": true
            },
            {
              "type": "wave",
              "name": "flare",
              "units": [
                {
                  "enemy": "h_archer",
                  "count": 2
                }
              ],
              "from": "north",
              "march": true
            }
          ]
        },
        {
          "when": {
            "type": "health",
            "who": "delane",
            "pct": 30
          },
          "do": [
            {
              "type": "say",
              "who": "delane",
              "text": "Отходим! Штормград должен узнать о вас!",
              "yell": true
            },
            {
              "type": "retreat",
              "who": "delane",
              "point": "north",
              "after": 6
            },
            {
              "type": "stage",
              "id": "finale",
              "delay": 6
            }
          ]
        }
      ]
    },
    {
      "id": "finale",
      "title": "Оргрим",
      "rules": [
        {
          "when": {
            "type": "start"
          },
          "do": [
            {
              "type": "spawn",
              "entry": 9100216,
              "point": "orgrim",
              "tag": "orgrim"
            },
            {
              "type": "say",
              "who": "orgrim",
              "text": "Хорошая работа. Первая кровь этого мира пролита.",
              "delay": 2
            },
            {
              "type": "say",
              "who": "orgrim",
              "text": "Чернорук будет доволен. А я пока не знаю, доволен ли я.",
              "delay": 6
            },
            {
              "type": "finish",
              "delay": 8
            }
          ]
        }
      ]
    }
  ]
}
