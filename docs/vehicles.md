# Vehicles

The cars, vans and buses around the line, and where their shapes come from. Each is a blueprint in millimetres in
`VEHICLES` in `src/vehicles.odin`; `forge/coach.odin` turns it into a body at four levels of detail. Look things up
before adding one, and add the source here.

| Vehicle | Length x width x height, wheelbase (mm) | Why it is here | Shape |
| --- | --- | --- | --- |
| Honda N-BOX | 3395 x 1475 x 1790, 2520 | Best-selling kei car [1][11] | Measured from the maker's drawing |
| Toyota HiAce | 4695 x 1695 x 1980, 2570 | Tradesmen and surfers; some carry a board on the roof | Measured from the maker's drawing [2] |
| Daihatsu Hijet Truck | 3395 x 1475 x 1780, 1900 | The kei truck of greengrocers and builders | Estimated; sizes from its twin, the Toyota Pixis Truck [3] |
| Suzuki Every | 3395 x 1475 x 1895, 2430 | Kei delivery van | Estimated; sizes [4] |
| Toyota Yaris | 3950 x 1695 x 1495, 2550 | Common small car | Estimated; sizes [5] |
| Toyota Sienta | 4260 x 1695 x 1695, 2750 | Common family car | Estimated; sizes [6] |
| Toyota Prius | 4600 x 1780 x 1430, 2750 | Common hybrid | Estimated; sizes [7] |
| Toyota JPN Taxi | 4400 x 1695 x 1750, 2750 | Taxi, only in traffic | Estimated; sizes [8] |
| Suzuki Jimny | 3395 with the spare wheel x 1475 x 1725, 2250 | Suits the beach and the steep lanes | Estimated; sizes [9] |
| Isuzu Erga | 10430 x 2485 x 2950, 5300 | Enoden buses run beside the line, only on main roads [10] | Estimated from photographs; sizes from general knowledge, not checked |

"Estimated" means that length, width, height and wheelbase are as published, and the outline between them was drawn by eye.

- **Mix.** No count of the cars in these streets was found. The mix (`vehicle_pick`) follows national sales [11] and what
  fits the lanes. Surf vans, taxis and the Jimny are given their share by judgement.
- **Paint.** Mostly white, black, silver and grey, as in national sales [12]. Vans and kei trucks are mostly white.
- **Plates.** Shonan and Yokohama, the offices for Fujisawa and Kamakura [13][14]. Yellow for kei cars, white for others,
  green for taxis and buses. The numbers are made up.
- **Traffic.** Cars keep left. Parked cars stand on forecourts that are wide and level enough. Where they stand is invented.

1. https://www.honda.co.jp/Nbox/common/pdf/nbox_spec_list.pdf
2. https://toyota.jp/pages/contents/hiacevan/005_b_023/4.0/pdf/spec/hiacevan_spec_202606.pdf
3. https://toyota.jp/pages/contents/pixistruck/002_b_008/4.0/pdf/spec/pixistruck_spec_202502.pdf
4. https://www.suzuki.co.jp/car/every_j_limited/detail/pdf/detail.pdf
5. https://toyota.jp/pages/contents/yaris/001_p_001/pdf/yaris_spec_202611.pdf
6. https://toyota.jp/pages/contents/sienta/003_p_001/pdf/sienta_spec_202608.pdf
7. https://toyota.jp/pages/contents/prius/005_p_001/pdf/prius_spec_202607.pdf
8. https://toyota.jp/pages/contents/jpntaxi/001_b_001/pdf/jpntaxi_spec_202605.pdf
9. https://www.suzuki.co.jp/car/jimny/performance_eco/
10. https://ja.wikipedia.org/wiki/江ノ電バス
11. https://kuruma-news.jp/post/999457
12. https://cobby.jp/car-color.html
13. https://ja.wikipedia.org/wiki/日本のナンバープレート
14. https://www.kanaloco.jp/news/life/article-1075491.html

No maker's badge is copied.

`--shot=out.png --lineup=9` renders them all; 19, 29 … 109 render one from both ends, and `--parked=N` looks at the
Nth parked car.
