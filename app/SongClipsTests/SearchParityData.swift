// Written by tools/search_parity.py from songclip.py. Do not edit.

let searchParityJSON = #"""
{
 "rankings": [
  {
   "artist": "Radiohead",
   "song": "Weird Fishes/Arpeggi",
   "albumSeconds": 318.187,
   "entries": [
    {
     "id": "9FKzTblm37g",
     "title": "Guitar Teacher REACTS: RADIOHEAD - Weird Fishes / Arpeggi (From the Basement) LIVE 4K",
     "channel": "Michael Palmisano",
     "uploader": "Michael Palmisano",
     "duration": 1330
    },
    {
     "id": "ZP95RRPlMTk",
     "title": "Radiohead - Weird Fishes/Arpeggi [HD]",
     "channel": "ExoArchive",
     "uploader": "ExoArchive",
     "duration": 320
    },
    {
     "id": "FcANFVcJeOM",
     "title": "Radiohead - Weird Fishes/Arpeggi (Scotch Mist)",
     "channel": "Radiohead",
     "uploader": "Radiohead",
     "duration": 330
    },
    {
     "id": "pcEJyvv6_kc",
     "title": "Weird Fishes/Arpeggi | Radiohead | From The Basement",
     "channel": "From The Basement",
     "uploader": "From The Basement",
     "duration": 339
    },
    {
     "id": "TNRCvG9YtYI",
     "title": "Radiohead - Weird Fishes -  by Tobias Stretch",
     "channel": "Radiohead",
     "uploader": "Radiohead",
     "duration": 356
    },
    {
     "id": "V_Ydoe4Q-Gg",
     "title": "Radiohead - Weird Fishes / Arpeggi",
     "channel": "noah2413",
     "uploader": "noah2413",
     "duration": 318
    },
    {
     "id": "EmIxWiDzljU",
     "title": "Weird Fishes Guitar Tutorial   Radiohead",
     "channel": "Marin Music Center",
     "uploader": "Marin Music Center",
     "duration": 1476
    },
    {
     "id": "-PDGrYjFg0c",
     "title": "Radiohead - Weird Fishes / Arpeggi (Lyrics On Screen)",
     "channel": "TheLampard80",
     "uploader": "TheLampard80",
     "duration": 319
    },
    {
     "id": "XtxEuJp1s-Y",
     "title": "Radiohead | Weird Fishes / Arpeggi (Unofficial Remaster)",
     "channel": "Abstraction Audio",
     "uploader": "Abstraction Audio",
     "duration": 320
    },
    {
     "id": "KAQS7NsF_4g",
     "title": "radiohead • weird fishes/arpeggi || sub español • lyrics",
     "channel": "1997us",
     "uploader": "1997us",
     "duration": 318
    },
    {
     "id": "1YwMPX858PA",
     "title": "Radiohead – Weird Fishes / Arpeggi (early)",
     "channel": "Daniel Stashkin",
     "uploader": "Daniel Stashkin",
     "duration": 342
    }
   ],
   "expected": [
    {
     "id": "ZP95RRPlMTk",
     "score": 100.0,
     "live": false,
     "badges": [
      {
       "label": "Length matches album",
       "kind": "good"
      }
     ]
    },
    {
     "id": "V_Ydoe4Q-Gg",
     "score": 100.0,
     "live": false,
     "badges": [
      {
       "label": "Length matches album",
       "kind": "good"
      }
     ]
    },
    {
     "id": "XtxEuJp1s-Y",
     "score": 100.0,
     "live": false,
     "badges": [
      {
       "label": "Length matches album",
       "kind": "good"
      }
     ]
    },
    {
     "id": "FcANFVcJeOM",
     "score": 90.0,
     "live": false,
     "badges": [
      {
       "label": "12 s longer than album",
       "kind": "warn"
      }
     ]
    },
    {
     "id": "-PDGrYjFg0c",
     "score": 65.0,
     "live": false,
     "badges": [
      {
       "label": "Lyrics",
       "kind": "warn"
      },
      {
       "label": "Length matches album",
       "kind": "good"
      }
     ]
    },
    {
     "id": "1YwMPX858PA",
     "score": 45.0,
     "live": false,
     "badges": [
      {
       "label": "24 s longer than album",
       "kind": "warn"
      }
     ]
    },
    {
     "id": "TNRCvG9YtYI",
     "score": 30.0,
     "live": false,
     "badges": [
      {
       "label": "38 s longer than album",
       "kind": "warn"
      }
     ]
    },
    {
     "id": "KAQS7NsF_4g",
     "score": 30.0,
     "live": false,
     "badges": [
      {
       "label": "Lyrics",
       "kind": "warn"
      },
      {
       "label": "Length matches album",
       "kind": "good"
      }
     ]
    },
    {
     "id": "pcEJyvv6_kc",
     "score": 10.0,
     "live": true,
     "badges": [
      {
       "label": "Live",
       "kind": "warn"
      },
      {
       "label": "21 s longer than album",
       "kind": "warn"
      }
     ]
    },
    {
     "id": "9FKzTblm37g",
     "score": -85.0,
     "live": true,
     "badges": [
      {
       "label": "Live",
       "kind": "warn"
      },
      {
       "label": "1012 s longer than album",
       "kind": "warn"
      }
     ]
    },
    {
     "id": "EmIxWiDzljU",
     "score": -90.0,
     "live": false,
     "badges": [
      {
       "label": "1158 s longer than album",
       "kind": "warn"
      }
     ]
    }
   ]
  },
  {
   "artist": "Radiohead",
   "song": "Weird Fishes/Arpeggi",
   "albumSeconds": 0,
   "entries": [
    {
     "id": "9FKzTblm37g",
     "title": "Guitar Teacher REACTS: RADIOHEAD - Weird Fishes / Arpeggi (From the Basement) LIVE 4K",
     "channel": "Michael Palmisano",
     "uploader": "Michael Palmisano",
     "duration": 1330
    },
    {
     "id": "ZP95RRPlMTk",
     "title": "Radiohead - Weird Fishes/Arpeggi [HD]",
     "channel": "ExoArchive",
     "uploader": "ExoArchive",
     "duration": 320
    },
    {
     "id": "FcANFVcJeOM",
     "title": "Radiohead - Weird Fishes/Arpeggi (Scotch Mist)",
     "channel": "Radiohead",
     "uploader": "Radiohead",
     "duration": 330
    },
    {
     "id": "pcEJyvv6_kc",
     "title": "Weird Fishes/Arpeggi | Radiohead | From The Basement",
     "channel": "From The Basement",
     "uploader": "From The Basement",
     "duration": 339
    },
    {
     "id": "TNRCvG9YtYI",
     "title": "Radiohead - Weird Fishes -  by Tobias Stretch",
     "channel": "Radiohead",
     "uploader": "Radiohead",
     "duration": 356
    },
    {
     "id": "V_Ydoe4Q-Gg",
     "title": "Radiohead - Weird Fishes / Arpeggi",
     "channel": "noah2413",
     "uploader": "noah2413",
     "duration": 318
    },
    {
     "id": "EmIxWiDzljU",
     "title": "Weird Fishes Guitar Tutorial   Radiohead",
     "channel": "Marin Music Center",
     "uploader": "Marin Music Center",
     "duration": 1476
    },
    {
     "id": "-PDGrYjFg0c",
     "title": "Radiohead - Weird Fishes / Arpeggi (Lyrics On Screen)",
     "channel": "TheLampard80",
     "uploader": "TheLampard80",
     "duration": 319
    },
    {
     "id": "XtxEuJp1s-Y",
     "title": "Radiohead | Weird Fishes / Arpeggi (Unofficial Remaster)",
     "channel": "Abstraction Audio",
     "uploader": "Abstraction Audio",
     "duration": 320
    },
    {
     "id": "KAQS7NsF_4g",
     "title": "radiohead • weird fishes/arpeggi || sub español • lyrics",
     "channel": "1997us",
     "uploader": "1997us",
     "duration": 318
    },
    {
     "id": "1YwMPX858PA",
     "title": "Radiohead – Weird Fishes / Arpeggi (early)",
     "channel": "Daniel Stashkin",
     "uploader": "Daniel Stashkin",
     "duration": 342
    }
   ],
   "expected": [
    {
     "id": "FcANFVcJeOM",
     "score": 90.0,
     "live": false,
     "badges": []
    },
    {
     "id": "ZP95RRPlMTk",
     "score": 65.0,
     "live": false,
     "badges": []
    },
    {
     "id": "V_Ydoe4Q-Gg",
     "score": 65.0,
     "live": false,
     "badges": []
    },
    {
     "id": "XtxEuJp1s-Y",
     "score": 65.0,
     "live": false,
     "badges": []
    },
    {
     "id": "1YwMPX858PA",
     "score": 65.0,
     "live": false,
     "badges": []
    },
    {
     "id": "TNRCvG9YtYI",
     "score": 50.0,
     "live": false,
     "badges": []
    },
    {
     "id": "pcEJyvv6_kc",
     "score": 30.0,
     "live": true,
     "badges": [
      {
       "label": "Live",
       "kind": "warn"
      }
     ]
    },
    {
     "id": "-PDGrYjFg0c",
     "score": 30.0,
     "live": false,
     "badges": [
      {
       "label": "Lyrics",
       "kind": "warn"
      }
     ]
    },
    {
     "id": "KAQS7NsF_4g",
     "score": -5.0,
     "live": false,
     "badges": [
      {
       "label": "Lyrics",
       "kind": "warn"
      }
     ]
    },
    {
     "id": "9FKzTblm37g",
     "score": -65.0,
     "live": true,
     "badges": [
      {
       "label": "Live",
       "kind": "warn"
      }
     ]
    },
    {
     "id": "EmIxWiDzljU",
     "score": -70.0,
     "live": false,
     "badges": []
    }
   ]
  },
  {
   "artist": "Phoebe Bridgers",
   "song": "Motion Sickness",
   "albumSeconds": 229.973,
   "entries": [
    {
     "id": "9sfYpolGCu8",
     "title": "Phoebe Bridgers - Motion Sickness (Official Video)",
     "channel": "Phoebe Bridgers",
     "uploader": "Phoebe Bridgers",
     "duration": 238
    },
    {
     "id": "b-d3dnxVgjQ",
     "title": "Motion Sickness - Phoebe Bridgers",
     "channel": "Chickadee Records",
     "uploader": "Chickadee Records",
     "duration": 230
    },
    {
     "id": "Y1GEpbDRlUM",
     "title": "Phoebe Bridgers - Motion Sickness (Lyrics)",
     "channel": "InvertOG",
     "uploader": "InvertOG",
     "duration": 230
    },
    {
     "id": "EgQQkQrPJ2I",
     "title": "Phoebe Bridgers - Motion Sickness (Live on KEXP)",
     "channel": "KEXP",
     "uploader": "KEXP",
     "duration": 280
    },
    {
     "id": "-hLJNZSIwP8",
     "title": "Phoebe Bridgers: NPR Music Tiny Desk Concert",
     "channel": "NPR Music",
     "uploader": "NPR Music",
     "duration": 751
    },
    {
     "id": "-HuTz2w4e5A",
     "title": "Phoebe Bridgers - \"Motion Sickness\" (XPoNential Music Festival 2018)",
     "channel": "WXPN",
     "uploader": "WXPN",
     "duration": 257
    },
    {
     "id": "4EKR01aEFE0",
     "title": "Phoebe Bridgers - Motion Sickness (Live at The Current)",
     "channel": "The Current",
     "uploader": "The Current",
     "duration": 261
    },
    {
     "id": "V2TdvGAdMsA",
     "title": "Phoebe Bridgers - Motion Sickness - Live Red Rocks Unpaused",
     "channel": "Joel Rosa",
     "uploader": "Joel Rosa",
     "duration": 239
    }
   ],
   "expected": [
    {
     "id": "b-d3dnxVgjQ",
     "score": 100.0,
     "live": false,
     "badges": [
      {
       "label": "Length matches album",
       "kind": "good"
      }
     ]
    },
    {
     "id": "9sfYpolGCu8",
     "score": 96.0,
     "live": false,
     "badges": [
      {
       "label": "Official",
       "kind": "plain"
      },
      {
       "label": "8 s longer than album",
       "kind": "warn"
      }
     ]
    },
    {
     "id": "Y1GEpbDRlUM",
     "score": 65.0,
     "live": false,
     "badges": [
      {
       "label": "Lyrics",
       "kind": "warn"
      },
      {
       "label": "Length matches album",
       "kind": "good"
      }
     ]
    },
    {
     "id": "V2TdvGAdMsA",
     "score": 30.0,
     "live": true,
     "badges": [
      {
       "label": "Live",
       "kind": "warn"
      },
      {
       "label": "9 s longer than album",
       "kind": "warn"
      }
     ]
    },
    {
     "id": "4EKR01aEFE0",
     "score": 10.0,
     "live": true,
     "badges": [
      {
       "label": "Live",
       "kind": "warn"
      },
      {
       "label": "31 s longer than album",
       "kind": "warn"
      }
     ]
    },
    {
     "id": "-HuTz2w4e5A",
     "score": 0.0,
     "live": true,
     "badges": [
      {
       "label": "Live",
       "kind": "warn"
      },
      {
       "label": "27 s longer than album",
       "kind": "warn"
      }
     ]
    },
    {
     "id": "EgQQkQrPJ2I",
     "score": -25.0,
     "live": true,
     "badges": [
      {
       "label": "Live",
       "kind": "warn"
      },
      {
       "label": "50 s longer than album",
       "kind": "warn"
      }
     ]
    },
    {
     "id": "-hLJNZSIwP8",
     "score": -65.0,
     "live": true,
     "badges": [
      {
       "label": "Live",
       "kind": "warn"
      },
      {
       "label": "521 s longer than album",
       "kind": "warn"
      }
     ]
    }
   ]
  },
  {
   "artist": "Oasis",
   "song": "Live Forever",
   "albumSeconds": 276.96,
   "entries": [
    {
     "id": "TDe1DqxwJoc",
     "title": "Oasis - Live Forever (Official HD Remastered Video)",
     "channel": "Oasis",
     "uploader": "Oasis",
     "duration": 278
    },
    {
     "id": "485CSGur7YE",
     "title": "Live Forever (Remastered)",
     "channel": "Oasis",
     "uploader": "Oasis",
     "duration": 277
    },
    {
     "id": "6qTPl5Do8mQ",
     "title": "Oasis - Live Forever (Official Video - US Version)",
     "channel": "Oasis",
     "uploader": "Oasis",
     "duration": 282
    },
    {
     "id": "MM6XG1DOwrs",
     "title": "Oasis - Live Forever (Acoustic) MTV 1994 (HD)",
     "channel": "OasisOfficialMusic",
     "uploader": "OasisOfficialMusic",
     "duration": 278
    },
    {
     "id": "5CK4kpg2IV0",
     "title": "Oasis - \"Live Forever\" (1995) | Live On Letterman",
     "channel": "Letterman",
     "uploader": "Letterman",
     "duration": 278
    },
    {
     "id": "sZvt2bteU6k",
     "title": "Oasis - Live Forever (Lyrics) (From Fountain of Youth)",
     "channel": "sleepy cat",
     "uploader": "sleepy cat",
     "duration": 277
    },
    {
     "id": "Th-IHpLgH_8",
     "title": "Oasis - Live Forever (Live)",
     "channel": "Oasis",
     "uploader": "Oasis",
     "duration": 254
    },
    {
     "id": "O3Svwhu_ZMo",
     "title": "Live Forever",
     "channel": "Oasis",
     "uploader": "Oasis",
     "duration": 277
    }
   ],
   "expected": [
    {
     "id": "TDe1DqxwJoc",
     "score": 131.0,
     "live": true,
     "badges": [
      {
       "label": "Official",
       "kind": "plain"
      },
      {
       "label": "Length matches album",
       "kind": "good"
      }
     ]
    },
    {
     "id": "485CSGur7YE",
     "score": 125.0,
     "live": true,
     "badges": [
      {
       "label": "Length matches album",
       "kind": "good"
      }
     ]
    },
    {
     "id": "O3Svwhu_ZMo",
     "score": 125.0,
     "live": true,
     "badges": [
      {
       "label": "Length matches album",
       "kind": "good"
      }
     ]
    },
    {
     "id": "6qTPl5Do8mQ",
     "score": 111.0,
     "live": true,
     "badges": [
      {
       "label": "Official",
       "kind": "plain"
      }
     ]
    },
    {
     "id": "MM6XG1DOwrs",
     "score": 100.0,
     "live": true,
     "badges": [
      {
       "label": "Length matches album",
       "kind": "good"
      }
     ]
    },
    {
     "id": "5CK4kpg2IV0",
     "score": 90.0,
     "live": true,
     "badges": [
      {
       "label": "Length matches album",
       "kind": "good"
      }
     ]
    },
    {
     "id": "Th-IHpLgH_8",
     "score": 70.0,
     "live": true,
     "badges": [
      {
       "label": "23 s shorter than album",
       "kind": "warn"
      }
     ]
    },
    {
     "id": "sZvt2bteU6k",
     "score": 65.0,
     "live": true,
     "badges": [
      {
       "label": "Lyrics",
       "kind": "warn"
      },
      {
       "label": "Length matches album",
       "kind": "good"
      }
     ]
    }
   ]
  },
  {
   "artist": "Beyoncé",
   "song": "Halo",
   "albumSeconds": 261.5,
   "entries": [
    {
     "id": "a1",
     "title": "Beyoncé - Halo (Official Audio)",
     "channel": "Beyoncé - Topic",
     "uploader": null,
     "duration": 261
    },
    {
     "id": "a2",
     "title": "BEYONCE - HALO (Sped Up)",
     "channel": "speedy",
     "uploader": null,
     "duration": 200
    },
    {
     "id": "a3",
     "title": "Halo 1 Hour Loop",
     "channel": "loops",
     "uploader": null,
     "duration": 3600
    },
    {
     "id": "a4",
     "title": "Beyoncé - Halo",
     "channel": "BeyonceVEVO",
     "uploader": null,
     "duration": 274
    },
    {
     "id": "a5",
     "title": "Halo (Unofficial Video)",
     "channel": null,
     "uploader": "fan",
     "duration": 40
    },
    {
     "id": "a6",
     "title": "Beyoncé - Halo (Live 2009)",
     "channel": "",
     "uploader": "Beyoncé",
     "duration": 300
    },
    {
     "id": "a7",
     "title": "Halo",
     "channel": "Beyonce",
     "uploader": null,
     "duration": 249
    },
    {
     "id": "a8",
     "title": "halo",
     "channel": "beyonce",
     "uploader": null,
     "duration": 249
    },
    {
     "id": "a9",
     "title": "Halo - Piano Version Tutorial",
     "channel": "Keys",
     "uploader": null,
     "duration": null
    },
    {
     "id": "a10",
     "title": null,
     "channel": null,
     "uploader": null,
     "duration": null
    }
   ],
   "expected": [
    {
     "id": "a1",
     "score": 170.0,
     "live": false,
     "badges": [
      {
       "label": "Topic: studio audio",
       "kind": "good"
      },
      {
       "label": "Official audio",
       "kind": "good"
      },
      {
       "label": "Length matches album",
       "kind": "good"
      }
     ]
    },
    {
     "id": "a4",
     "score": 98.0,
     "live": false,
     "badges": [
      {
       "label": "Official",
       "kind": "plain"
      },
      {
       "label": "12 s longer than album",
       "kind": "warn"
      }
     ]
    },
    {
     "id": "a7",
     "score": 90.0,
     "live": false,
     "badges": [
      {
       "label": "12 s shorter than album",
       "kind": "warn"
      }
     ]
    },
    {
     "id": "a8",
     "score": 90.0,
     "live": false,
     "badges": [
      {
       "label": "12 s shorter than album",
       "kind": "warn"
      }
     ]
    },
    {
     "id": "a6",
     "score": 25.0,
     "live": true,
     "badges": [
      {
       "label": "Live",
       "kind": "warn"
      },
      {
       "label": "38 s longer than album",
       "kind": "warn"
      }
     ]
    },
    {
     "id": "a2",
     "score": 10.0,
     "live": false,
     "badges": [
      {
       "label": "Sped up",
       "kind": "warn"
      },
      {
       "label": "62 s shorter than album",
       "kind": "warn"
      }
     ]
    },
    {
     "id": "a10",
     "score": 0.0,
     "live": false,
     "badges": []
    },
    {
     "id": "a5",
     "score": -20.0,
     "live": false,
     "badges": [
      {
       "label": "222 s shorter than album",
       "kind": "warn"
      }
     ]
    },
    {
     "id": "a9",
     "score": -30.0,
     "live": false,
     "badges": []
    },
    {
     "id": "a3",
     "score": -75.0,
     "live": false,
     "badges": [
      {
       "label": "3338 s longer than album",
       "kind": "warn"
      }
     ]
    }
   ]
  },
  {
   "artist": "Massive Attack",
   "song": "Teardrop (Remix)",
   "albumSeconds": 0,
   "entries": [
    {
     "id": "b1",
     "title": "Massive Attack - Teardrop (Remix)",
     "channel": "MassiveAttackVEVO",
     "uploader": null,
     "duration": 330
    },
    {
     "id": "b2",
     "title": "Massive Attack - Teardrop (Cover) Lyrics",
     "channel": "someone",
     "uploader": null,
     "duration": 331
    },
    {
     "id": "b3",
     "title": "Massive Attack - Teardrop [Official Video] 1998",
     "channel": "Massive Attack",
     "uploader": null,
     "duration": 330
    },
    {
     "id": "b4",
     "title": "Teardrop – Massive Attack | Live at Glastonbury",
     "channel": "BBC Music",
     "uploader": null,
     "duration": 359
    }
   ],
   "expected": [
    {
     "id": "b1",
     "score": 88.0,
     "live": false,
     "badges": [
      {
       "label": "Official",
       "kind": "plain"
      }
     ]
    },
    {
     "id": "b3",
     "score": 46.0,
     "live": false,
     "badges": [
      {
       "label": "Official",
       "kind": "plain"
      }
     ]
    },
    {
     "id": "b4",
     "score": -10.0,
     "live": true,
     "badges": [
      {
       "label": "Live",
       "kind": "warn"
      }
     ]
    },
    {
     "id": "b2",
     "score": -45.0,
     "live": false,
     "badges": [
      {
       "label": "Cover",
       "kind": "warn"
      }
     ]
    }
   ]
  },
  {
   "artist": "",
   "song": "",
   "albumSeconds": 100,
   "entries": [
    {
     "id": "c1",
     "title": "Anything",
     "channel": "Anyone",
     "uploader": null,
     "duration": 100
    },
    {
     "id": "c2",
     "title": "Other",
     "channel": "",
     "uploader": null,
     "duration": 91
    }
   ],
   "expected": [
    {
     "id": "c1",
     "score": 35.0,
     "live": false,
     "badges": [
      {
       "label": "Length matches album",
       "kind": "good"
      }
     ]
    },
    {
     "id": "c2",
     "score": 0.0,
     "live": false,
     "badges": [
      {
       "label": "9 s shorter than album",
       "kind": "warn"
      }
     ]
    }
   ]
  }
 ],
 "names": [
  {
   "video": {
    "title": "Guitar Teacher REACTS: RADIOHEAD - Weird Fishes / Arpeggi (From the Basement) LIVE 4K",
    "channel": "Michael Palmisano",
    "uploader": "Michael Palmisano"
   },
   "artist": "Guitar Teacher REACTS",
   "song": "RADIOHEAD - Weird Fishes / Arpeggi"
  },
  {
   "video": {
    "title": "Radiohead - Weird Fishes/Arpeggi [HD]",
    "channel": "ExoArchive",
    "uploader": "ExoArchive"
   },
   "artist": "Radiohead",
   "song": "Weird Fishes/Arpeggi"
  },
  {
   "video": {
    "title": "Radiohead - Weird Fishes/Arpeggi (Scotch Mist)",
    "channel": "Radiohead",
    "uploader": "Radiohead"
   },
   "artist": "Radiohead",
   "song": "Weird Fishes/Arpeggi"
  },
  {
   "video": {
    "title": "Weird Fishes/Arpeggi | Radiohead | From The Basement",
    "channel": "From The Basement",
    "uploader": "From The Basement"
   },
   "artist": "From The Basement",
   "song": "Weird Fishes/Arpeggi"
  },
  {
   "video": {
    "title": "Radiohead - Weird Fishes -  by Tobias Stretch",
    "channel": "Radiohead",
    "uploader": "Radiohead"
   },
   "artist": "Radiohead",
   "song": "Weird Fishes -  by Tobias Stretch"
  },
  {
   "video": {
    "title": "Radiohead - Weird Fishes / Arpeggi",
    "channel": "noah2413",
    "uploader": "noah2413"
   },
   "artist": "Radiohead",
   "song": "Weird Fishes / Arpeggi"
  },
  {
   "video": {
    "title": "Weird Fishes Guitar Tutorial   Radiohead",
    "channel": "Marin Music Center",
    "uploader": "Marin Music Center"
   },
   "artist": "Marin Music Center",
   "song": "Weird Fishes Guitar Tutorial   Radiohead"
  },
  {
   "video": {
    "title": "Radiohead - Weird Fishes / Arpeggi (Lyrics On Screen)",
    "channel": "TheLampard80",
    "uploader": "TheLampard80"
   },
   "artist": "Radiohead",
   "song": "Weird Fishes / Arpeggi"
  },
  {
   "video": {
    "title": "Radiohead | Weird Fishes / Arpeggi (Unofficial Remaster)",
    "channel": "Abstraction Audio",
    "uploader": "Abstraction Audio"
   },
   "artist": "Abstraction Audio",
   "song": "Radiohead"
  },
  {
   "video": {
    "title": "radiohead • weird fishes/arpeggi || sub español • lyrics",
    "channel": "1997us",
    "uploader": "1997us"
   },
   "artist": "1997us",
   "song": "radiohead • weird fishes/arpeggi || sub español • lyrics"
  },
  {
   "video": {
    "title": "Radiohead – Weird Fishes / Arpeggi (early)",
    "channel": "Daniel Stashkin",
    "uploader": "Daniel Stashkin"
   },
   "artist": "Radiohead",
   "song": "Weird Fishes / Arpeggi"
  },
  {
   "video": {
    "title": "Phoebe Bridgers - Motion Sickness (Official Video)",
    "channel": "Phoebe Bridgers",
    "uploader": "Phoebe Bridgers"
   },
   "artist": "Phoebe Bridgers",
   "song": "Motion Sickness"
  },
  {
   "video": {
    "title": "Motion Sickness - Phoebe Bridgers",
    "channel": "Chickadee Records",
    "uploader": "Chickadee Records"
   },
   "artist": "Motion Sickness",
   "song": "Phoebe Bridgers"
  },
  {
   "video": {
    "title": "Phoebe Bridgers - Motion Sickness (Lyrics)",
    "channel": "InvertOG",
    "uploader": "InvertOG"
   },
   "artist": "Phoebe Bridgers",
   "song": "Motion Sickness"
  },
  {
   "video": {
    "title": "Phoebe Bridgers - Motion Sickness (Live on KEXP)",
    "channel": "KEXP",
    "uploader": "KEXP"
   },
   "artist": "Phoebe Bridgers",
   "song": "Motion Sickness"
  },
  {
   "video": {
    "title": "Phoebe Bridgers: NPR Music Tiny Desk Concert",
    "channel": "NPR Music",
    "uploader": "NPR Music"
   },
   "artist": "Phoebe Bridgers",
   "song": "NPR Music Tiny Desk Concert"
  },
  {
   "video": {
    "title": "Phoebe Bridgers - \"Motion Sickness\" (XPoNential Music Festival 2018)",
    "channel": "WXPN",
    "uploader": "WXPN"
   },
   "artist": "Phoebe Bridgers -",
   "song": "Motion Sickness"
  },
  {
   "video": {
    "title": "Phoebe Bridgers - Motion Sickness (Live at The Current)",
    "channel": "The Current",
    "uploader": "The Current"
   },
   "artist": "Phoebe Bridgers",
   "song": "Motion Sickness"
  },
  {
   "video": {
    "title": "Phoebe Bridgers - Motion Sickness - Live Red Rocks Unpaused",
    "channel": "Joel Rosa",
    "uploader": "Joel Rosa"
   },
   "artist": "Phoebe Bridgers",
   "song": "Motion Sickness -"
  },
  {
   "video": {
    "title": "Oasis - Live Forever (Official HD Remastered Video)",
    "channel": "Oasis",
    "uploader": "Oasis"
   },
   "artist": "Oasis",
   "song": "Oasis -"
  },
  {
   "video": {
    "title": "Live Forever (Remastered)",
    "channel": "Oasis",
    "uploader": "Oasis"
   },
   "artist": "Oasis",
   "song": "Live Forever"
  },
  {
   "video": {
    "title": "Oasis - Live Forever (Official Video - US Version)",
    "channel": "Oasis",
    "uploader": "Oasis"
   },
   "artist": "Oasis",
   "song": "Oasis -"
  },
  {
   "video": {
    "title": "Oasis - Live Forever (Acoustic) MTV 1994 (HD)",
    "channel": "OasisOfficialMusic",
    "uploader": "OasisOfficialMusic"
   },
   "artist": "OasisOfficialMusic",
   "song": "Oasis -"
  },
  {
   "video": {
    "title": "Oasis - \"Live Forever\" (1995) | Live On Letterman",
    "channel": "Letterman",
    "uploader": "Letterman"
   },
   "artist": "Oasis -",
   "song": "Live Forever"
  },
  {
   "video": {
    "title": "Oasis - Live Forever (Lyrics) (From Fountain of Youth)",
    "channel": "sleepy cat",
    "uploader": "sleepy cat"
   },
   "artist": "sleepy cat",
   "song": "Oasis -"
  },
  {
   "video": {
    "title": "Oasis - Live Forever (Live)",
    "channel": "Oasis",
    "uploader": "Oasis"
   },
   "artist": "Oasis",
   "song": "Oasis -"
  },
  {
   "video": {
    "title": "Live Forever",
    "channel": "Oasis",
    "uploader": "Oasis"
   },
   "artist": "Oasis",
   "song": "Live Forever"
  },
  {
   "video": {
    "title": "Ignored",
    "artist": "Radiohead, Someone",
    "track": " Nude "
   },
   "artist": "Radiohead",
   "song": "Nude"
  },
  {
   "video": {
    "title": "Song Title",
    "channel": "Some Artist - Topic"
   },
   "artist": "Some Artist",
   "song": "Song Title"
  },
  {
   "video": {
    "title": "Artist: The Song (Official Video)",
    "channel": "x"
   },
   "artist": "Artist",
   "song": "The Song"
  },
  {
   "video": {
    "title": "Big Thief “Not” live at Bonnaroo",
    "channel": "Big Thief"
   },
   "artist": "Big Thief",
   "song": "Not"
  },
  {
   "video": {
    "title": "Not // Live in Paris",
    "channel": "Big Thief"
   },
   "artist": "Big Thief",
   "song": "Not"
  },
  {
   "video": {
    "title": "Song Name ft. Guest - Remix",
    "channel": "Chan"
   },
   "artist": "Chan",
   "song": "Song Name"
  },
  {
   "video": {
    "title": "Song Name feat. Guest",
    "channel": "Chan"
   },
   "artist": "Chan",
   "song": "Song Name"
  },
  {
   "video": {
    "title": "Liverpool Song",
    "channel": "Band"
   },
   "artist": "Band",
   "song": "Liverpool Song"
  },
  {
   "video": {
    "title": "\"Quoted Song\" by nobody",
    "channel": "The Channel"
   },
   "artist": "The Channel",
   "song": "Quoted Song"
  },
  {
   "video": {
    "title": "Artist — Song ｜ Session",
    "uploader": "Up"
   },
   "artist": "Artist",
   "song": "Song"
  },
  {
   "video": {
    "title": "",
    "channel": null
   },
   "artist": "",
   "song": ""
  }
 ]
}
"""#
