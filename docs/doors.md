# Doors

How a stop works on the Enoden, and how the game does it (`src/doors.odin`).

Every Enoden train carries a conductor as well as a driver [1][2]. The conductor works the doors; the driver does not.
The driver stops at the mark, keeps the brake on, and waits for two things in order: the lamp, then the buzzer.

| Step | On the line | Basis | In the game |
| --- | --- | --- | --- |
| Arrival | The conductor opens the doors and watches people get off and on | [1] | About a second after a stop within 3.6 m of the mark with the brake on |
| Departure bell | At stations that control the single line, the station master tells the conductor when to go, and the bell rings | [1] | At every station, 11 s before departure and only with the signal clear |
| Closing | The conductor closes with a switch in the rear cab | [1] | When nobody is in a doorway. After 10 s of bell nobody else steps aboard |
| Something caught | The doors open again. A driver calls this common | [1] | Now and then, and whenever somebody is in the way |
| Lamp | With every door shut the driver's lamp lights and the lamps on the car sides go out. Without it the train takes no power | [1] | The same; the first lamp on the desk, 戸閉 |
| Buzzer | The conductor buzzes the driver, who looks at the lamp again and leaves | [1] | The same. Leaving earlier costs 10 points |

So a driver need not count passengers. Look at the lamp, listen for the buzzer.

**I work the doors** on the title screen (or `--doors=own`) makes the driver do it alone, as on one-man lines. No Enoden train
runs this way [2]. There the driver watches the platform on monitors and mirrors and checks the side lamps [3]; here
the panel counts who is still boarding. Shut the doors on somebody and they open again, for 10 points less.

Our assumptions: the length and sound of the bell, one long buzz, all the timings, and the bell at every station.
Not modelled: at Koshigoe the platform is too short, so some doors stay shut [2].

1. Japan Transport Safety Board, railway serious incident report RI2023-1-1 (a door open between stations, 24 July
   2022). It quotes the crew and the company's operating rules, articles 197, 200 and 205.
   https://jtsb.mlit.go.jp/railway/rep-inci/RI2023-1-1.pdf
2. https://ja.wikipedia.org/wiki/江ノ島電鉄
3. https://shireishitsu.com/one-man-train/
