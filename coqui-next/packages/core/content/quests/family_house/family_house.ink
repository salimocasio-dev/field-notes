// Quest playback jumps directly to a named knot. The index exposes every cue and both
// learner genders to the Ink gate. Its choices are for authoring validation only.
VAR learner_is_girl = false
* [Boy]
  ~ learner_is_girl = false
  -> catalogue
* [Girl]
  ~ learner_is_girl = true
  -> catalogue

=== catalogue ===
* [house_now_you] -> house_now_you
* [q0SayMami_result] -> q0SayMami_result
* [q0SayMami_speech_assisted] -> q0SayMami_speech_assisted
* [q0SayMami_speech_entry] -> q0SayMami_speech_entry
* [q1TapDoor_entry] -> q1TapDoor_entry
* [q1TapWindow_entry] -> q1TapWindow_entry
* [q1MeetAbuela_speech_model] -> q1MeetAbuela_speech_model
* [q1MeetAbuela_speech_result] -> q1MeetAbuela_speech_result
* [q1TapWindowAgain_entry] -> q1TapWindowAgain_entry
* [q2HowAreYou_model] -> q2HowAreYou_model
* [q2HowAreYou_entry] -> q2HowAreYou_entry
* [q2OpenDoor_entry] -> q2OpenDoor_entry
* [q2CloseDoor_entry] -> q2CloseDoor_entry
* [q3PickWater1_entry] -> q3PickWater1_entry
* [q3PickWater2_entry] -> q3PickWater2_entry
* [q3GiveAbuela2_result] -> q3GiveAbuela2_result
* [q4PickJuice_entry] -> q4PickJuice_entry
* [q4PickJuiceMama_entry] -> q4PickJuiceMama_entry
* [q4PickWaterMama_entry] -> q4PickWaterMama_entry
* [q5PickWater1_entry] -> q5PickWater1_entry
* [q5WaterBig_entry] -> q5WaterBig_entry
* [q5TapSmall_entry] -> q5TapSmall_entry
* [q5PickWater2_entry] -> q5PickWater2_entry
* [q5WaterSmall_result] -> q5WaterSmall_result
* [q5WaterSmall_speech_model] -> q5WaterSmall_speech_model
* [q6AskWater_model] -> q6AskWater_model
* [q6AskWater_redirect1] -> q6AskWater_redirect1
* [q6AskWater_entry] -> q6AskWater_entry
* [q6JuiceOffer_yes_model] -> q6JuiceOffer_yes_model
* [q6JuiceOffer_no_model] -> q6JuiceOffer_no_model
* [q6JuiceOffer_entry] -> q6JuiceOffer_entry
* [q6JuiceOffer_settle_entry] -> q6JuiceOffer_settle_entry
* [q7PickGlass_entry] -> q7PickGlass_entry
* [q7PutGlass_entry] -> q7PutGlass_entry
* [q7Goodbye_speech_model] -> q7Goodbye_speech_model
* [q7CheckVentana_entry] -> q7CheckVentana_entry
* [q7CloseWindow_entry] -> q7CloseWindow_entry
* [q7OpenWindow_entry] -> q7OpenWindow_entry
* [q7CloseWindowFinal_entry] -> q7CloseWindowFinal_entry
* [q8TapHouse_entry] -> q8TapHouse_entry
* [q8CheckPuerta_entry] -> q8CheckPuerta_entry
* [q8GreetPapi_entry] -> q8GreetPapi_entry
* [q8GreetPapi_speech_model] -> q8GreetPapi_speech_model
* [q8GreetPapi_speech_result] -> q8GreetPapi_speech_result
* [q8OpenDoorPapi_entry] -> q8OpenDoorPapi_entry
* [q8EnterLiving_entry] -> q8EnterLiving_entry
* [q9EnterKitchen_entry] -> q9EnterKitchen_entry
* [q9CheckAbuela_entry] -> q9CheckAbuela_entry
* [q9HungryChoice_yes_model] -> q9HungryChoice_yes_model
* [q9HungryChoice_no_model] -> q9HungryChoice_no_model
* [q9HungryChoice_entry] -> q9HungryChoice_entry
* [q9TakeGuineo_entry] -> q9TakeGuineo_entry
* [q9AnotherGuineo_entry] -> q9AnotherGuineo_entry
* [q10PickGuineo_entry] -> q10PickGuineo_entry
* [q10GivePapaGuineo_result] -> q10GivePapaGuineo_result
* [q10GivePapaGuineo_speech_model] -> q10GivePapaGuineo_speech_model
* [q10GoFrontJuice_entry] -> q10GoFrontJuice_entry
* [q10GivePapaJuice_entry] -> q10GivePapaJuice_entry
* [q11NeedMessy_entry] -> q11NeedMessy_entry
* [q11SitKidChair_entry] -> q11SitKidChair_entry
* [q11MamaChair_entry] -> q11MamaChair_entry
* [q11KidSofa_entry] -> q11KidSofa_entry
* [q12GoFrontWater_entry] -> q12GoFrontWater_entry
* [q12GoPatio_entry] -> q12GoPatio_entry
* [q12MeetSofia_entry] -> q12MeetSofia_entry
* [q12MeetSofia_speech_model] -> q12MeetSofia_speech_model
* [q12WantPlay_yes_model] -> q12WantPlay_yes_model
* [q12WantPlay_no_model] -> q12WantPlay_no_model
* [q12WantPlay_entry] -> q12WantPlay_entry
* [q12Ball1_GG_entry] -> q12Ball1_GG_entry
* [q12Ball1_GP_entry] -> q12Ball1_GP_entry
* [q12Ball1_PG_entry] -> q12Ball1_PG_entry
* [q12Ball1_PP_entry] -> q12Ball1_PP_entry
* [q12Ball2_GG_entry] -> q12Ball2_GG_entry
* [q12Ball2_PG_entry] -> q12Ball2_PG_entry
* [q12Ball2_PP_entry] -> q12Ball2_PP_entry
* [q12Ball2_GP_entry] -> q12Ball2_GP_entry
* [q12Ball3_GG_entry] -> q12Ball3_GG_entry
* [q12Ball3_PP_entry] -> q12Ball3_PP_entry
* [q12SofiaPlays_entry] -> q12SofiaPlays_entry
* [q12Goodbye_speech_model] -> q12Goodbye_speech_model
* [q13GoBath_viaLiving_entry] -> q13GoBath_viaLiving_entry
* [q13WashHands_entry] -> q13WashHands_entry
* [q13TakeEat_speech_model] -> q13TakeEat_speech_model
* [q13TakeEat_speech_entry] -> q13TakeEat_speech_entry
* [q14GoFront_entry] -> q14GoFront_entry
* [q14CheckCasa_entry] -> q14CheckCasa_entry
* [q14CheckCierra_entry] -> q14CheckCierra_entry
* [q14HelloAbuela_model] -> q14HelloAbuela_model
* [q14HelloAbuela_redirect1] -> q14HelloAbuela_redirect1
* [q14HelloAbuela_entry] -> q14HelloAbuela_entry
* [q14NeedThirstJuice_entry] -> q14NeedThirstJuice_entry
* [q14CheckSilla_entry] -> q14CheckSilla_entry
* [q14CheckVaso_entry] -> q14CheckVaso_entry
* [q14CheckToma_entry] -> q14CheckToma_entry
* [q14AbuelaRests_entry] -> q14AbuelaRests_entry
* [q15CheckAbre_entry] -> q15CheckAbre_entry
* [q15CheckSeSienta_entry] -> q15CheckSeSienta_entry
* [q15NeedMessySelf_find_entry] -> q15NeedMessySelf_find_entry
* [q15GoBedroom_entry] -> q15GoBedroom_entry
* [q15SleepBed_result] -> q15SleepBed_result
* [q15SleepBed_entry] -> q15SleepBed_entry

=== house_now_you ===
Ahora tú. # speaker: mama # audio: a1_house_v4_ahora_tu
-> END

=== q0SayMami_result ===
{
- learner_is_girl:
  ¡Hola, mamá! Soy Mami. # speaker: mama # audio: a1_house_v3_q00_hola_soy_mami_girl
- else:
  ¡Hola, papá! Soy Mami. # speaker: mama # audio: a1_house_v3_q00_hola_soy_mami_boy
}
-> END

=== q0SayMami_speech_assisted ===
¡Soy Mami! Ven. # speaker: mama # audio: a1_house_v4_q00_soy_mami_ven
-> END

=== q0SayMami_speech_entry ===
¿Puedes decir… Ma — mi? # speaker: mama # audio: a1_house_v3_q00_puedes_decir_mami
-> END

=== q1TapDoor_entry ===
¡Mira! La casa. # speaker: mama # audio: a1_mama_intro_house_v1
Ven. Mira, la puerta. Toca la puerta. # speaker: mama # audio: a1_house_v3_q01_ven_mira_puerta
-> END

=== q1TapWindow_entry ===
Mira, la ventana. Toca la ventana. # speaker: mama # audio: a1_house_v3_q01_mira_ventana_toca
-> END

=== q1MeetAbuela_speech_model ===
¡Hola, Abuela! # speaker: mama # audio: a1_house_v4_q01_hola_abuela
-> END

=== q1MeetAbuela_speech_result ===
{
- learner_is_girl:
  ¡Hola, mamá! Soy Abuela. # speaker: abuela # audio: a1_house_v3_q01_hola_soy_abuela_girl
- else:
  ¡Hola, papá! Soy Abuela. # speaker: abuela # audio: a1_house_v3_q01_hola_soy_abuela_boy
}
¿Cómo estás, Abuela? # speaker: mama # audio: a1_house_v3_q02_como_estas_abuela
Estoy bien, gracias. # speaker: abuela # audio: a1_house_v4_q01_estoy_bien_gracias
-> END

=== q1TapWindowAgain_entry ===
¡Adiós! # speaker: abuela # audio: a1_house_v4_abuela_adios
¿Dónde está Abuela? ¡No está! # speaker: mama # audio: a1_house_v4_q01_donde_esta_abuela_no_esta
¿Y Abuela? Toca la ventana otra vez. # speaker: mama # audio: a1_house_v3_q01_y_abuela_toca_ventana
-> END

=== q2HowAreYou_model ===
¡Bien, gracias! # speaker: mama # audio: a1_house_v4_q02_bien_gracias
-> END

=== q2HowAreYou_entry ===
{
- learner_is_girl:
  ¿Cómo estás, mamá? # speaker: abuela # audio: a1_house_v3_abuela_como_estas_girl
- else:
  ¿Cómo estás, papá? # speaker: abuela # audio: a1_house_v3_abuela_como_estas_boy
}
-> END

=== q2OpenDoor_entry ===
Abre la puerta. # speaker: abuela # audio: a1_house_v3_q02_abre_la_puerta
-> END

=== q2CloseDoor_entry ===
Cierra la puerta, por favor. # speaker: mama # audio: a1_house_v4_q02_cierra_la_puerta_por_favor
-> END

=== q3PickWater1_entry ===
Ay, qué calor. Tengo sed. Quiero agua. # speaker: abuela # audio: a1_house_v3_q03_calor_tengo_sed_agua
Mira. Un vaso de agua. # speaker: mama # audio: a1_house_v3_q03_mira_vaso_agua
-> END

=== q3PickWater2_entry ===
Mmm. Más agua, por favor. # speaker: abuela # audio: a1_house_v3_q03_mas_agua_por_favor
-> END

=== q3GiveAbuela2_result ===
{
- learner_is_girl:
  ¡Gracias, mamá! # speaker: abuela # audio: a1_house_v3_q03_gracias_child_girl
- else:
  ¡Gracias, papá! # speaker: abuela # audio: a1_house_v3_q03_gracias_child_boy
}
-> END

=== q4PickJuice_entry ===
Ahora quiero jugo. Un vaso de jugo, por favor. # speaker: abuela # audio: a1_house_v3_q04_abuela_ahora_quiero_jugo
Mira. Un vaso de jugo. # speaker: mama # audio: a1_house_v3_q04_mira_vaso_jugo
-> END

=== q4PickJuiceMama_entry ===
¡Sí! Quiero jugo, por favor. # speaker: mama # audio: a1_house_v4_q04_si_quiero_jugo_por_favor
-> END

=== q4PickWaterMama_entry ===
Qué rico. Ahora quiero agua. # speaker: mama # audio: a1_house_v4_q04_que_rico_ahora_quiero_agua
-> END

=== q5PickWater1_entry ===
Las matas tienen sed. Agua, por favor. # speaker: abuela # audio: a1_house_v4_q05_matas_tienen_sed_agua
-> END

=== q5WaterBig_entry ===
Esta mata es grande. Toca la mata grande. # speaker: abuela # audio: a1_house_v3_q05_mata_grande
-> END

=== q5TapSmall_entry ===
Y esta mata es pequeña. Toca la mata pequeña. # speaker: abuela # audio: a1_house_v3_q05_mata_pequena
-> END

=== q5PickWater2_entry ===
La pequeña tiene sed. Más agua, por favor. # speaker: abuela # audio: a1_house_v4_q05_pequena_tiene_sed_mas_agua
-> END

=== q5WaterSmall_result ===
¡Qué lindas mis matas! # speaker: abuela # audio: a1_house_v3_q05_que_lindas_matas
{
- learner_is_girl:
  ¡Gracias, mamá! # speaker: abuela # audio: a1_house_v3_q03_gracias_child_girl
- else:
  ¡Gracias, papá! # speaker: abuela # audio: a1_house_v3_q03_gracias_child_boy
}
-> END

=== q5WaterSmall_speech_model ===
De nada. # speaker: mama # audio: a1_house_v3_q06_de_nada
-> END

=== q6AskWater_model ===
Agua, por favor. # speaker: mama # audio: a1_house_v4_q06_agua_por_favor
-> END

=== q6AskWater_redirect1 ===
Agua, por favor. # speaker: mama # audio: a1_house_v4_q06_agua_por_favor
-> END

=== q6AskWater_entry ===
{
- learner_is_girl:
  ¿Tienes sed, mamá? # speaker: abuela # audio: a1_house_v4_q06_tienes_sed_girl
- else:
  ¿Tienes sed, papá? # speaker: abuela # audio: a1_house_v4_q06_tienes_sed_boy
}
-> END

=== q6JuiceOffer_yes_model ===
¡Sí, por favor! # speaker: mama # audio: a1_house_v4_q06_si_por_favor
-> END

=== q6JuiceOffer_no_model ===
No, gracias. # speaker: mama # audio: a1_house_v4_q06_no_gracias
-> END

=== q6JuiceOffer_entry ===
{
- learner_is_girl:
  ¿Quieres jugo, mamá? # speaker: abuela # audio: a1_house_v4_q06_quieres_jugo_girl
- else:
  ¿Quieres jugo, papá? # speaker: abuela # audio: a1_house_v4_q06_quieres_jugo_boy
}
-> END

=== q6JuiceOffer_settle_entry ===
{
- learner_is_girl:
  ¿Quieres jugo, mamá? # speaker: abuela # audio: a1_house_v4_q06_quieres_jugo_girl
- else:
  ¿Quieres jugo, papá? # speaker: abuela # audio: a1_house_v4_q06_quieres_jugo_boy
}
-> END

=== q7PickGlass_entry ===
Mira. El vaso de Abuela. Recoge el vaso. # speaker: mama # audio: a1_house_v3_q07_mira_vaso_abuela_recoge
-> END

=== q7PutGlass_entry ===
Pon el vaso en la mesa. # speaker: mama # audio: a1_house_v3_q07_pon_vaso_en_mesa
-> END

=== q7Goodbye_speech_model ===
¡Adiós, Abuela! # speaker: mama # audio: a1_house_v4_q07_adios_abuela
-> END

=== q7CheckVentana_entry ===
{
- learner_is_girl:
  ¡Mamá! ¡Abre la ventana! # speaker: abuela # audio: a1_house_v3_q07_abuela_abre_la_ventana_girl
- else:
  ¡Papá! ¡Abre la ventana! # speaker: abuela # audio: a1_house_v3_q07_abuela_abre_la_ventana_boy
}
-> END

=== q7CloseWindow_entry ===
Ahora… cierra. Cierra la ventana. # speaker: abuela # audio: a1_house_v3_q07_ahora_cierra_ventana
-> END

=== q7OpenWindow_entry ===
Abre la ventana. # speaker: mama # audio: a1_house_v3_q07_mama_abre_la_ventana
-> END

=== q7CloseWindowFinal_entry ===
Cierra la ventana. # speaker: mama # audio: a1_house_v3_q07_mama_cierra_ventana
-> END

=== q8TapHouse_entry ===
¿Tienes hambre? Mira, la casa. # speaker: mama # audio: a1_house_v4_q08_tienes_hambre_mira_la_casa
-> END

=== q8CheckPuerta_entry ===
Toca la puerta. # speaker: mama # audio: a1_house_v3_q08_toca_la_puerta
-> END

=== q8GreetPapi_entry ===
¿Quién es? # speaker: papa # audio: a1_house_v3_q08_papa_quien_es
-> END

=== q8GreetPapi_speech_model ===
¡Hola, Papi! # speaker: mama # audio: a1_house_v4_q08_hola_papi
-> END

=== q8GreetPapi_speech_result ===
{
- learner_is_girl:
  ¡Hola, mamá! Soy Papi. # speaker: papa # audio: a1_house_v3_q08_papa_hola_soy_papi_girl
- else:
  ¡Hola, papá! Soy Papi. # speaker: papa # audio: a1_house_v3_q08_papa_hola_soy_papi_boy
}
-> END

=== q8OpenDoorPapi_entry ===
¡Entra! ¡Abre! # speaker: papa # audio: a1_house_v3_q08_papa_entra_abre
-> END

=== q8EnterLiving_entry ===
Ven. Entra a la casa. Vamos a la sala. # speaker: mama # audio: a1_house_v3_q08_ven_entra_sala
-> END

=== q9EnterKitchen_entry ===
¡A comer! Vamos a la cocina. # speaker: mama # audio: a1_house_v4_q09_a_comer_vamos_cocina
-> END

=== q9CheckAbuela_entry ===
Abuela tiene comida. Ve con Abuela. # speaker: mama # audio: a1_house_v3_q09_abuela_tiene_comida
-> END

=== q9HungryChoice_yes_model ===
¡Sí! # speaker: mama # audio: a1_mama_context_05
-> END

=== q9HungryChoice_no_model ===
No, ahora no. # speaker: mama # audio: a1_house_v4_q09_no_ahora_no
-> END

=== q9HungryChoice_entry ===
{
- learner_is_girl:
  ¿Tienes hambre, mamá? # speaker: abuela # audio: a1_house_v3_q09_tienes_hambre_girl
- else:
  ¿Tienes hambre, papá? # speaker: abuela # audio: a1_house_v3_q09_tienes_hambre_boy
}
-> END

=== q9TakeGuineo_entry ===
Toma. # speaker: abuela # audio: a1_house_v3_q09_abuela_toma
-> END

=== q9AnotherGuineo_entry ===
¿Quieres otro guineo? # speaker: abuela # audio: a1_house_v4_q09_quieres_otro_banana
-> END

=== q10PickGuineo_entry ===
Papi está en la sala. # speaker: mama # audio: a1_house_v3_q10_papi_en_la_sala
-> END

=== q10GivePapaGuineo_result ===
Toma, Papi. Un guineo. # speaker: mama # audio: a1_house_v4_q10_toma_papi_un_banana
{
- learner_is_girl:
  ¡Gracias, mamá! # speaker: papa # audio: a1_house_v3_q10_papa_gracias_girl
- else:
  ¡Gracias, papá! # speaker: papa # audio: a1_house_v3_q10_papa_gracias_boy
}
-> END

=== q10GivePapaGuineo_speech_model ===
De nada. # speaker: mama # audio: a1_mama_context_13
-> END

=== q10GoFrontJuice_entry ===
El jugo está afuera. # speaker: mama # audio: a1_house_v3_q10_jugo_esta_afuera
-> END

=== q10GivePapaJuice_entry ===
Toma, Papi. Tu jugo. # speaker: mama # audio: a1_house_v4_q10_toma_papi_tu_jugo
-> END

=== q11NeedMessy_entry ===
¡Ay, no! ¡Qué reguero! # speaker: papa # audio: a1_house_v4_q11_papa_ay_no_que_reguero
-> END

=== q11SitKidChair_entry ===
Ven, descansa. Siéntate en la silla. # speaker: papa # audio: a1_house_v4_q11_papa_ven_descansa_silla
-> END

=== q11MamaChair_entry ===
Uf, yo también. Yo quiero la silla. # speaker: mama # audio: a1_house_v3_q11_mama_uf_quiero_silla
-> END

=== q11KidSofa_entry ===
Y Papi se sienta aquí. # speaker: papa # audio: a1_house_v4_q11_papa_se_sienta_aqui
-> END

=== q12GoFrontWater_entry ===
Las flores tienen sed. Un vaso de agua, por favor. # speaker: mama # audio: a1_house_v4_q12_flores_tienen_sed_agua
-> END

=== q12GoPatio_entry ===
Sofía está en el patio. Vamos al patio. # speaker: mama # audio: a1_house_v3_q12_sofia_en_el_patio
-> END

=== q12MeetSofia_entry ===
¡Mira quién llegó! Soy Sofía. # speaker: hermana # audio: a1_house_v4_q12_sofia_mira_quien_llego
-> END

=== q12MeetSofia_speech_model ===
¡Hola, Sofía! # speaker: mama # audio: a1_house_v4_q12_hola_sofia
-> END

=== q12WantPlay_yes_model ===
¡Sí, quiero jugar! # speaker: mama # audio: a1_house_v4_q12_si_quiero_jugar
-> END

=== q12WantPlay_no_model ===
Ahora no, gracias. # speaker: mama # audio: a1_house_v4_q12_ahora_no_gracias
-> END

=== q12WantPlay_entry ===
¡Qué lindas! ¿Quieres jugar? # speaker: hermana # audio: a1_house_v4_q12_sofia_que_lindas_quieres_jugar
-> END

=== q12Ball1_GG_entry ===
¡A jugar! Toca la bola grande. # speaker: hermana # audio: a1_house_v3_q12_sofia_a_jugar_grande
-> END

=== q12Ball1_GP_entry ===
¡A jugar! Toca la bola grande. # speaker: hermana # audio: a1_house_v3_q12_sofia_a_jugar_grande
-> END

=== q12Ball1_PG_entry ===
¡A jugar! Toca la bola pequeña. # speaker: hermana # audio: a1_house_v4_q12_sofia_a_jugar_pequena
-> END

=== q12Ball1_PP_entry ===
¡A jugar! Toca la bola pequeña. # speaker: hermana # audio: a1_house_v4_q12_sofia_a_jugar_pequena
-> END

=== q12Ball2_GG_entry ===
Ahora la bola grande. # speaker: hermana # audio: a1_house_v4_q12_sofia_ahora_bola_grande
-> END

=== q12Ball2_PG_entry ===
Ahora la bola grande. # speaker: hermana # audio: a1_house_v4_q12_sofia_ahora_bola_grande
-> END

=== q12Ball2_PP_entry ===
Ahora la bola pequeña. # speaker: hermana # audio: a1_house_v3_q12_sofia_bola_pequena
-> END

=== q12Ball2_GP_entry ===
Ahora la bola pequeña. # speaker: hermana # audio: a1_house_v3_q12_sofia_bola_pequena
-> END

=== q12Ball3_GG_entry ===
Ahora la bola pequeña. # speaker: hermana # audio: a1_house_v3_q12_sofia_bola_pequena
-> END

=== q12Ball3_PP_entry ===
Ahora la bola grande. # speaker: hermana # audio: a1_house_v4_q12_sofia_ahora_bola_grande
-> END

=== q12SofiaPlays_entry ===
¡Mira! ¡La bola grande! # speaker: hermana # audio: a1_house_v4_q12_sofia_mira_la_bola_grande
-> END

=== q12Goodbye_speech_model ===
¡Adiós, Sofía! # speaker: mama # audio: a1_house_v4_q12_adios_sofia
-> END

=== q13GoBath_viaLiving_entry ===
¡Ay, no! Las manos. Vamos al baño. # speaker: mama # audio: a1_house_v4_q13_ay_no_manos_vamos_bano
-> END

=== q13WashHands_entry ===
Agua y jabón. Lávate las manos. # speaker: mama # audio: a1_house_v3_q13_agua_y_jabon
-> END

=== q13TakeEat_speech_model ===
¡Gracias, Abuela! # speaker: mama # audio: a1_house_v4_q13_gracias_abuela
-> END

=== q13TakeEat_speech_entry ===
{
- learner_is_girl:
  ¡Buen provecho, mamá! # speaker: abuela # audio: a1_house_v3_q13_buen_provecho_child_girl
- else:
  ¡Buen provecho, papá! # speaker: abuela # audio: a1_house_v3_q13_buen_provecho_child_boy
}
-> END

=== q14GoFront_entry ===
{
- learner_is_girl:
  Vamos afuera, mamá. # speaker: mama # audio: a1_house_v3_q14_vamos_afuera_girl
- else:
  Vamos afuera, papá. # speaker: mama # audio: a1_house_v3_q14_vamos_afuera_boy
}
-> END

=== q14CheckCasa_entry ===
Abuela está en la casa. ¿Dónde está la casa? # speaker: mama # audio: a1_house_v3_q14_abuela_en_la_casa
-> END

=== q14CheckCierra_entry ===
¡Ay, qué viento! ¡Cierra! # speaker: mama # audio: a1_house_v4_q14_ay_que_viento_cierra
-> END

=== q14HelloAbuela_model ===
Abuela, ¿cómo estás? # speaker: mama # audio: a1_house_v4_q14_abuela_como_estas
-> END

=== q14HelloAbuela_redirect1 ===
Abuela, ¿cómo estás? # speaker: mama # audio: a1_house_v4_q14_abuela_como_estas
-> END

=== q14HelloAbuela_entry ===
¡Hola! # speaker: abuela # audio: a1_house_v3_q07_abuela_hola_ventana
¡Hola, Abuela! ¡Qué rico huele! # speaker: mama # audio: a1_mama_greet_abuela_03
-> END

=== q14NeedThirstJuice_entry ===
¡Uf, qué calor! # speaker: abuela # audio: a1_house_v4_q14_abuela_uf_que_calor
-> END

=== q14CheckSilla_entry ===
Estoy cansada. ¿Dónde está la silla? # speaker: mama # audio: a1_house_v3_q14_estoy_cansada_silla
-> END

=== q14CheckVaso_entry ===
¡Ay, un vaso! Recoge el vaso. # speaker: mama # audio: a1_house_v3_q14_ay_un_vaso_recoge
-> END

=== q14CheckToma_entry ===
Hace calor. Toma agua. # speaker: mama # audio: a1_house_v4_q14_hace_calor_toma_agua
-> END

=== q14AbuelaRests_entry ===
¡Qué rico aquí afuera! # speaker: mama # audio: a1_house_v3_q14_que_rico_afuera
-> END

=== q15CheckAbre_entry ===
¡Abre, por favor! # speaker: papa # audio: a1_house_v4_q15_papa_abre_por_favor
-> END

=== q15CheckSeSienta_entry ===
Ven. Siéntate. # speaker: mama # audio: a1_house_v3_q14_ven_sientate
-> END

=== q15NeedMessySelf_find_entry ===
Antes de dormir, las manos. # speaker: mama # audio: a1_house_v4_q15_antes_de_dormir_las_manos
-> END

=== q15GoBedroom_entry ===
Ya es de noche. A dormir. Vamos al cuarto. # speaker: mama # audio: a1_house_v3_q15_ya_es_de_noche_cuarto
-> END

=== q15SleepBed_result ===
{
- learner_is_girl:
  Hasta mañana, mamá. # speaker: mama # audio: a1_house_v3_q15_hasta_manana_girl
- else:
  Hasta mañana, papá. # speaker: mama # audio: a1_house_v3_q15_hasta_manana_boy
}
-> END

=== q15SleepBed_entry ===
Mira, la cama. Acuéstate. # speaker: mama # audio: a1_house_v3_q15_mira_cama_acuestate
-> END
