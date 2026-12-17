/* # spekaer: ignored
   EXTERNAL unknown(prop)
   INCLUDE anywhere.ink */
-> market
=== market ===
Buenos días. # speaker: ana # audio: greeting # vocab: llave, café
Hay algo en esta caja.
* [Buscar la llave # vocab: llave]
    ~ giveProp(world_props.id_props_006b00650079)
    -> box
* [Mirar la puerta # vocab: café]
    -> hall
=== box ===
Mira bien.
Aquí está la caja.
* [Abre la caja]
    ~ teachVocab("llave")
    La caja está abierta.
    -> END
* [Deja la caja]
    ~ takeProp((id_props_006b00650079))
    Dejamos la caja.
    -> END
=== hall ===
Esta es la puerta.
{holdingProp("key"):
    -> keyHall
- else:
    -> noKeyHall
}
=== keyHall ===
Tienes una llave.
~ unlockDoor("front-door")
Puedes entrar.
-> END
=== noKeyHall ===
No tienes una llave.
{doorUnlocked(world_doors.id_doors_00660072006f006e0074002d0064006f006f0072):
    La puerta está abierta.
    ~ lockDoor("front-door")
- else:
    La puerta está cerrada.
}
Volvemos al mercado.
-> END
=== function lessonNumber() ===
~ return 1
