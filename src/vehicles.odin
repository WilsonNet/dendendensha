// The cars, vans and buses of the Shonan coast. Each is a blueprint in millimetres, x from the front bumper and h from
// the ground, as on the makers' drawings; where the numbers come from is in docs/vehicles.md. forge.coach turns a
// blueprint into a body at any level of detail.
package enoden

import "../forge"
import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:sync"
import "core:thread"

Vehicle :: enum { N_Box, Hijet, Every, Yaris, Sienta, Prius, Taxi, HiAce, Jimny, Bus }
Look :: enum { Paint, Black, Gloss, Glass, Tinted, Gap, Head, Tail, Amber, Chrome, Silver, Grille, White, Livery_A, Livery_B, Lit }
Rim :: enum { Cover, Steel, Dark, Blades, Fins, Hub }
Plate :: enum { Kei, Private, Trade, Kei_Cargo }
Mark :: struct { view: forge.View, look: Look, pts: []vec3, line: f32, fine, one: bool } // on a view: (x, h) from the side, (sideways, h) from front and rear; one: not mirrored, or on the kerb side only
Vehicle_Spec :: struct {
	name:          string,
	l, w, h:       f32,
	axle, wb:      f32,       // front axle from the bumper, wheelbase
	tyre, rim:     f32,       // diameters
	track:         f32,
	style:         Rim,
	side:          []vec3,    // x, h, radius
	sill_w, roof_w: f32,      // full widths at the sill and the roof's edge
	belt, eave:    f32,       // heights of the widest line and of the roof's edge
	nose, tail:    [3]f32,    // plan at the waist: width across the end, how far back it reaches full width, radius
	roof:          [4]f32,    // plan of the roof: x of its front and rear edge, width there, radius
	soft:          f32,
	arch:          f32,       // gap between tyre and arch
	seats:         [2]f32,    // x of the front and rear seat backs
	mirror:        [2]f32,    // x, h
	plate:         [2]f32,    // heights, front and rear
	kind:          Plate,
	handles:       []vec2,
	marks:         []Mark,
}
VEHICLE_LODS :: 4
Vehicle_Mesh :: struct { lod: [VEHICLE_LODS]Mesh, wheel: Mesh, axle: [2]f32, r, track, len, h: f32 }

VEHICLES := [Vehicle]Vehicle_Spec {
	.N_Box = {
		name = "Honda N-BOX", l = 3395, w = 1475, h = 1790, axle = 442, wb = 2520, tyre = 557, rim = 372, track = 1305, style = .Cover,
		side = {{40, 217, 40}, {0, 301, 60}, {2, 640, 200}, {5, 924, 50}, {37, 1012, 60}, {136, 1073, 140}, {521, 1112, 60}, {830, 1640, 110}, {1183, 1737, 500}, {2099, 1766, 1500}, {3146, 1750, 300}, {3300, 1712, 40}, {3322, 1256, 200}, {3368, 1125, 60}, {3395, 640, 300}, {3395, 301, 60}, {3303, 254, 40}, {3000, 190, 60}, {400, 190, 60}},
		sill_w = 1420, roof_w = 1240, belt = 880, eave = 1700, nose = {1240, 260, 200}, tail = {1330, 160, 120}, roof = {760, 3350, 1120, 160}, soft = .07, arch = 42,
		seats = {1750, 2620}, mirror = {1090, 1190}, plate = {520, 960}, kind = .Kei, handles = {{1600, 1000}, {2010, 1005}},
		marks = {
			{.Front, .Glass, {{-60, 1135, 0}, {628, 1135, 60}, {548, 1628, 60}, {-60, 1640, 0}}, 0, false, false},
			{.Side, .Glass, {{690, 1140, 20}, {925, 1140, 20}, {1120, 1600, 20}, {935, 1590, 20}}, 0, true, false},
			{.Side, .Glass, {{1130, 1152, 40}, {1705, 1170, 40}, {1755, 1623, 40}, {1245, 1623, 60}, {1135, 1380, 60}}, 0, false, false},
			{.Side, .Tinted, {{1938, 1176, 40}, {2530, 1190, 40}, {2560, 1623, 40}, {1955, 1623, 40}}, 0, false, false},
			{.Side, .Tinted, {{2700, 1190, 40}, {2930, 1208, 90}, {3058, 1310, 60}, {3020, 1625, 70}, {2700, 1632, 30}}, 0, false, false},
			{.Side, .Gloss, {{1090, 1135, 30}, {2600, 1165, 30}, {2620, 1640, 30}, {1200, 1640, 60}}, 0, false, false},
			{.Rear, .Tinted, {{-60, 1200, 0}, {565, 1200, 60}, {530, 1630, 60}, {-60, 1630, 0}}, 0, false, false},
			{.Front, .Head, {{425, 751, 70}, {720, 757, 60}, {720, 924, 50}, {425, 924, 70}}, 0, false, false},
			{.Side, .Head, {{0, 757, 10}, {250, 775, 60}, {285, 924, 40}, {0, 924, 10}}, 0, false, false},
			{.Front, .Silver, {{-60, 806, 0}, {410, 806, 12}, {410, 822, 12}, {-60, 822, 0}}, 0, true, false},
			{.Front, .Grille, {{-60, 300, 0}, {500, 300, 60}, {560, 440, 50}, {-60, 440, 0}}, 0, false, false},
			{.Front, .Gap, {{-60, 938, 0}, {735, 938, 0}, {735, 944, 0}, {-60, 944, 0}}, 0, true, false},
			{.Rear, .Tail, {{590, 775, 40}, {740, 775, 30}, {740, 1250, 30}, {600, 1250, 40}}, 0, false, false},
			{.Side, .Tail, {{3262, 830, 40}, {3400, 770, 20}, {3400, 1250, 20}, {3255, 1215, 50}}, 0, false, false},
			{.Side, .Gap, {{845, 285, 70}, {1812, 285, 10}, {1820, 1715, 10}, {1190, 1690, 90}, {850, 1112, 60}}, 5, true, false},
			{.Side, .Gap, {{1812, 285, 10}, {2540, 285, 100}, {2690, 480, 100}, {2690, 1715, 60}, {1820, 1715, 10}}, 5, true, false},
			{.Side, .Gap, {{2700, 688, 0}, {3310, 712, 0}, {3310, 734, 0}, {2700, 710, 0}}, 0, true, false},
			{.Side, .Gap, {{2965, 915, 85}, {3135, 915, 85}, {3135, 1085, 85}, {2965, 1085, 85}}, 4, true, false},
			{.Rear, .Gap, {{-60, 470, 0}, {580, 470, 50}, {585, 1690, 60}, {-60, 1690, 0}}, 5, true, false},
			{.Front, .Black, {{-900, 150, 0}, {900, 150, 0}, {900, 262, 0}, {-900, 262, 0}}, 0, false, false},
		},
	},
	.Hijet = { // only the cab is a coach; the bed is built up from plates
		name = "Daihatsu Hijet Truck", l = 1345, w = 1475, h = 1780, axle = 700, wb = 1900, tyre = 537, rim = 330, track = 1305, style = .Steel,
		side = {{30, 230, 40}, {0, 480, 100}, {14, 800, 200}, {80, 1010, 120}, {230, 1130, 60}, {690, 1690, 90}, {1000, 1780, 300}, {1290, 1755, 60}, {1335, 700, 60}, {1335, 420, 40}, {1000, 300, 40}},
		sill_w = 1420, roof_w = 1230, belt = 850, eave = 1700, nose = {1260, 200, 180}, tail = {1420, 60, 60}, roof = {600, 1345, 1120, 140}, soft = .07, arch = 45,
		seats = {1180, 1290}, mirror = {520, 1210}, plate = {470, 520}, kind = .Kei_Cargo, handles = {{1080, 960}},
		marks = {
			{.Front, .Glass, {{-60, 1150, 0}, {640, 1150, 60}, {548, 1680, 70}, {-60, 1690, 0}}, 0, false, false},
			{.Side, .Glass, {{470, 1085, 40}, {1130, 1098, 50}, {1140, 1625, 60}, {770, 1625, 60}}, 0, false, false},
			{.Rear, .Glass, {{-60, 1120, 0}, {520, 1120, 60}, {500, 1580, 60}, {-60, 1580, 0}}, 0, false, false},
			{.Front, .Head, {{400, 740, 60}, {740, 800, 50}, {740, 990, 60}, {520, 900, 60}}, 0, false, false},
			{.Side, .Head, {{0, 760, 10}, {110, 800, 40}, {260, 985, 40}, {0, 960, 10}}, 0, false, false},
			{.Front, .Chrome, {{-60, 770, 0}, {390, 755, 20}, {470, 850, 30}, {-60, 850, 0}}, 0, false, false},
			{.Front, .Grille, {{-60, 330, 0}, {430, 330, 40}, {470, 460, 30}, {-60, 460, 0}}, 0, false, false},
			{.Side, .Gap, {{330, 330, 60}, {1200, 330, 60}, {1205, 1690, 60}, {715, 1690, 70}, {330, 1130, 60}}, 5, true, false},
			{.Front, .Gap, {{-60, 880, 0}, {720, 1010, 0}, {720, 1016, 0}, {-60, 886, 0}}, 0, true, false},
		},
	},
	.Every = {
		name = "Suzuki Every", l = 3395, w = 1475, h = 1895, axle = 480, wb = 2430, tyre = 537, rim = 330, track = 1300, style = .Steel,
		side = {{35, 230, 40}, {0, 450, 100}, {24, 830, 250}, {80, 985, 90}, {330, 1125, 70}, {815, 1705, 110}, {1400, 1880, 700}, {2900, 1888, 400}, {3290, 1840, 80}, {3372, 1100, 400}, {3395, 450, 80}, {3365, 270, 40}, {3000, 205, 60}, {420, 205, 60}},
		sill_w = 1430, roof_w = 1240, belt = 850, eave = 1790, nose = {1290, 180, 170}, tail = {1400, 80, 80}, roof = {760, 3340, 1130, 120}, soft = .07, arch = 45,
		seats = {1280, 2250}, mirror = {640, 1230}, plate = {470, 760}, kind = .Kei_Cargo, handles = {{1210, 985}, {1450, 990}},
		marks = {
			{.Front, .Glass, {{-60, 1150, 0}, {635, 1150, 60}, {560, 1690, 70}, {-60, 1705, 0}}, 0, false, false},
			{.Side, .Glass, {{560, 1100, 40}, {1240, 1112, 40}, {1260, 1700, 50}, {880, 1690, 70}}, 0, false, false},
			{.Side, .Tinted, {{1420, 1115, 40}, {2150, 1125, 40}, {2160, 1700, 50}, {1430, 1700, 50}}, 0, false, false},
			{.Side, .Tinted, {{2320, 1130, 40}, {3020, 1140, 180}, {3140, 1700, 60}, {2320, 1700, 50}}, 0, false, false},
			{.Rear, .Tinted, {{-60, 1130, 0}, {580, 1130, 60}, {540, 1700, 60}, {-60, 1700, 0}}, 0, false, false},
			{.Front, .Head, {{500, 700, 40}, {760, 700, 30}, {760, 1015, 30}, {490, 960, 50}}, 0, false, false},
			{.Side, .Head, {{0, 705, 10}, {190, 715, 40}, {225, 1010, 50}, {0, 1000, 10}}, 0, false, false},
			{.Front, .Grille, {{-60, 800, 0}, {470, 815, 20}, {470, 880, 20}, {-60, 870, 0}}, 0, false, false},
			{.Front, .Grille, {{-60, 480, 0}, {400, 480, 40}, {450, 640, 40}, {-60, 640, 0}}, 0, false, false},
			{.Rear, .Tail, {{620, 640, 30}, {740, 640, 20}, {740, 990, 20}, {620, 990, 30}}, 0, false, false},
			{.Side, .Tail, {{3320, 645, 20}, {3400, 645, 10}, {3400, 985, 10}, {3310, 985, 20}}, 0, false, false},
			{.Side, .Gap, {{425, 380, 60}, {1328, 330, 10}, {1335, 1770, 20}, {850, 1750, 90}, {430, 1110, 60}}, 5, true, false},
			{.Side, .Gap, {{1328, 330, 10}, {2140, 330, 90}, {2230, 520, 90}, {2235, 1770, 60}, {1335, 1770, 20}}, 5, true, false},
			{.Side, .Gap, {{2240, 985, 0}, {3180, 990, 0}, {3180, 1012, 0}, {2240, 1007, 0}}, 0, true, false},
			{.Rear, .Gap, {{-60, 560, 0}, {600, 560, 50}, {600, 1790, 60}, {-60, 1790, 0}}, 5, true, false},
			{.Front, .Gap, {{-60, 940, 0}, {735, 1035, 0}, {735, 1041, 0}, {-60, 946, 0}}, 0, true, false},
		},
	},
	.Yaris = {
		name = "Toyota Yaris", l = 3950, w = 1695, h = 1495, axle = 800, wb = 2550, tyre = 603, rim = 410, track = 1480, style = .Blades,
		side = {{90, 180, 40}, {0, 440, 160}, {55, 715, 160}, {250, 850, 260}, {1010, 1010, 160}, {1750, 1440, 260}, {2150, 1497, 700}, {3050, 1435, 700}, {3510, 1350, 40}, {3770, 1010, 160}, {3910, 890, 60}, {3950, 550, 200}, {3870, 265, 60}, {3500, 180, 60}, {600, 170, 60}},
		sill_w = 1610, roof_w = 1180, belt = 700, eave = 1400, nose = {1000, 620, 480}, tail = {1150, 420, 340}, roof = {1650, 3620, 940, 260}, soft = .13, arch = 40,
		seats = {2130, 2980}, mirror = {1420, 1010}, plate = {420, 640}, kind = .Private, handles = {{1960, 880}, {2830, 930}},
		marks = {
			{.Front, .Glass, {{-60, 1015, 0}, {680, 1000, 70}, {500, 1432, 60}, {-60, 1452, 0}}, 0, false, false},
			{.Side, .Glass, {{1360, 975, 40}, {2080, 990, 30}, {2110, 1400, 40}, {1830, 1385, 160}}, 0, false, false},
			{.Side, .Tinted, {{2200, 995, 30}, {2920, 1060, 60}, {3130, 1200, 60}, {2900, 1355, 120}, {2210, 1402, 40}}, 0, false, false},
			{.Side, .Gloss, {{1320, 955, 40}, {2920, 1035, 80}, {3190, 1200, 60}, {2900, 1385, 160}, {2110, 1428, 200}, {1780, 1395, 200}}, 0, false, false},
			{.Rear, .Tinted, {{-60, 1010, 0}, {560, 1010, 80}, {470, 1330, 50}, {-60, 1345, 0}}, 0, false, false},
			{.Front, .Head, {{470, 660, 60}, {790, 760, 60}, {800, 850, 40}, {520, 760, 50}}, 0, false, false},
			{.Side, .Head, {{60, 650, 30}, {330, 730, 60}, {560, 850, 40}, {200, 800, 60}}, 0, false, false},
			{.Front, .Gloss, {{-60, 230, 0}, {420, 230, 60}, {560, 400, 60}, {430, 590, 70}, {-60, 600, 0}}, 14, false, false},
			{.Front, .Grille, {{-60, 230, 0}, {420, 230, 60}, {560, 400, 60}, {430, 590, 70}, {-60, 600, 0}}, 0, false, false},
			{.Front, .Black, {{640, 330, 20}, {740, 330, 20}, {720, 470, 20}, {660, 470, 20}}, 0, true, false},
			{.Rear, .Tail, {{430, 860, 30}, {860, 850, 30}, {860, 985, 40}, {520, 950, 40}}, 0, false, false},
			{.Side, .Tail, {{3600, 900, 30}, {3960, 850, 20}, {3960, 960, 20}, {3560, 985, 30}}, 0, false, false},
			{.Rear, .Gloss, {{-60, 855, 0}, {440, 855, 20}, {520, 960, 20}, {-60, 960, 0}}, 0, false, false},
			{.Rear, .Black, {{-60, 200, 0}, {620, 200, 60}, {560, 420, 60}, {-60, 420, 0}}, 0, false, false},
			{.Side, .Gap, {{1190, 270, 90}, {2145, 270, 10}, {2155, 1430, 20}, {1790, 1410, 180}, {1110, 940, 60}}, 5, true, false},
			{.Side, .Gap, {{2145, 270, 10}, {2790, 280, 100}, {3010, 560, 160}, {3030, 1000, 60}, {2900, 1400, 120}, {2155, 1430, 20}}, 5, true, false},
			{.Rear, .Gap, {{-60, 490, 0}, {500, 490, 60}, {590, 860, 60}, {520, 1380, 60}, {-60, 1380, 0}}, 5, true, false},
			{.Top, .Gap, {{-60, 175, 0}, {560, 330, 200}, {690, 1000, 60}, {-60, 1010, 0}}, 5, true, false},
		},
	},
	.Sienta = {
		name = "Toyota Sienta", l = 4260, w = 1695, h = 1695, axle = 840, wb = 2750, tyre = 622, rim = 410, track = 1488, style = .Blades,
		side = {{70, 190, 40}, {0, 480, 140}, {45, 800, 120}, {180, 935, 160}, {900, 1125, 140}, {1550, 1580, 180}, {2200, 1693, 900}, {3700, 1645, 500}, {4010, 1600, 50}, {4140, 1060, 200}, {4240, 800, 120}, {4260, 480, 80}, {4190, 270, 50}, {3700, 185, 60}, {600, 180, 60}},
		sill_w = 1620, roof_w = 1330, belt = 800, eave = 1600, nose = {1150, 460, 340}, tail = {1380, 200, 170}, roof = {1480, 4120, 1160, 200}, soft = .09, arch = 42,
		seats = {1990, 2950}, mirror = {1330, 1130}, plate = {500, 800}, kind = .Private, handles = {{1840, 980}, {2200, 985}},
		marks = {
			{.Front, .Glass, {{-60, 1130, 0}, {700, 1120, 70}, {590, 1570, 60}, {-60, 1588, 0}}, 0, false, false},
			{.Side, .Glass, {{1020, 1085, 30}, {1190, 1085, 30}, {1380, 1330, 30}, {1330, 1330, 30}}, 0, true, false},
			{.Side, .Glass, {{1290, 1080, 60}, {1960, 1092, 40}, {1990, 1555, 50}, {1600, 1545, 110}}, 0, false, false},
			{.Side, .Tinted, {{2130, 1095, 50}, {2920, 1105, 60}, {2930, 1560, 60}, {2140, 1560, 50}}, 0, false, false},
			{.Side, .Tinted, {{3080, 1108, 50}, {3720, 1130, 90}, {3800, 1520, 90}, {3080, 1545, 60}}, 0, false, false},
			{.Rear, .Tinted, {{-60, 1080, 0}, {600, 1080, 60}, {550, 1560, 60}, {-60, 1570, 0}}, 0, false, false},
			{.Front, .Head, {{470, 740, 60}, {840, 800, 60}, {840, 930, 60}, {540, 880, 70}}, 0, false, false},
			{.Side, .Head, {{30, 760, 20}, {360, 810, 60}, {460, 930, 60}, {60, 890, 30}}, 0, false, false},
			{.Front, .Silver, {{-60, 330, 0}, {430, 330, 60}, {520, 700, 80}, {-60, 700, 0}}, 14, false, false},
			{.Front, .Grille, {{-60, 330, 0}, {430, 330, 60}, {520, 700, 80}, {-60, 700, 0}}, 0, false, false},
			{.Front, .Black, {{560, 200, 60}, {860, 200, 0}, {860, 470, 60}, {610, 440, 60}}, 0, false, false},
			{.Side, .Black, {{1240, 330, 40}, {2990, 330, 40}, {2990, 470, 40}, {1290, 470, 40}}, 0, false, false},
			{.Rear, .Black, {{-60, 200, 0}, {900, 200, 0}, {900, 430, 40}, {-60, 430, 0}}, 0, false, false},
			{.Rear, .Tail, {{640, 760, 40}, {860, 760, 30}, {860, 1240, 30}, {660, 1240, 50}}, 0, false, false},
			{.Side, .Tail, {{4080, 790, 30}, {4270, 770, 20}, {4270, 1230, 20}, {4020, 1200, 40}}, 0, false, false},
			{.Side, .Gap, {{1170, 280, 80}, {2045, 280, 10}, {2055, 1620, 20}, {1560, 1590, 130}, {1050, 1070, 60}}, 5, true, false},
			{.Side, .Gap, {{2045, 280, 10}, {2850, 280, 120}, {3000, 520, 120}, {3005, 1620, 60}, {2055, 1620, 20}}, 5, true, false},
			{.Side, .Gap, {{3010, 985, 0}, {4030, 1000, 0}, {4030, 1022, 0}, {3010, 1007, 0}}, 0, true, false},
			{.Rear, .Gap, {{-60, 470, 0}, {610, 470, 60}, {620, 1610, 60}, {-60, 1620, 0}}, 5, true, false},
			{.Top, .Gap, {{-60, 150, 0}, {600, 330, 160}, {740, 880, 60}, {-60, 900, 0}}, 5, true, false},
		},
	},
	.Prius = {
		name = "Toyota Prius", l = 4600, w = 1780, h = 1430, axle = 974, wb = 2750, tyre = 678, rim = 490, track = 1565, style = .Blades,
		side = {{100, 170, 40}, {0, 430, 140}, {45, 670, 90}, {300, 790, 300}, {1120, 960, 500}, {2040, 1395, 500}, {2380, 1432, 900}, {3300, 1310, 1200}, {4300, 1020, 400}, {4530, 985, 30}, {4570, 800, 60}, {4600, 520, 120}, {4470, 250, 60}, {4100, 175, 60}, {700, 160, 60}},
		sill_w = 1690, roof_w = 1140, belt = 700, eave = 1320, nose = {980, 760, 560}, tail = {1240, 520, 400}, roof = {1900, 4250, 900, 300}, soft = .14, arch = 34,
		seats = {2420, 3250}, mirror = {1650, 985}, plate = {380, 640}, kind = .Private, handles = {{2150, 840}},
		marks = {
			{.Front, .Glass, {{-60, 965, 0}, {700, 945, 80}, {480, 1385, 60}, {-60, 1402, 0}}, 0, false, false},
			{.Side, .Glass, {{1560, 950, 50}, {2290, 965, 30}, {2330, 1330, 40}, {2090, 1325, 200}}, 0, false, false},
			{.Side, .Tinted, {{2400, 968, 30}, {3180, 1010, 60}, {3350, 1130, 80}, {3080, 1265, 200}, {2430, 1332, 60}}, 0, false, false},
			{.Side, .Gloss, {{1470, 930, 40}, {3280, 990, 60}, {3560, 1130, 90}, {3080, 1290, 300}, {2300, 1360, 300}, {2050, 1340, 260}}, 0, false, false},
			{.Rear, .Tinted, {{-60, 1025, 0}, {600, 1025, 60}, {450, 1300, 60}, {-60, 1312, 0}}, 0, false, false},
			{.Front, .Head, {{420, 640, 30}, {880, 660, 30}, {880, 790, 30}, {760, 790, 30}, {740, 715, 30}, {430, 700, 30}}, 0, false, false},
			{.Side, .Head, {{40, 640, 20}, {330, 640, 20}, {600, 790, 30}, {390, 780, 30}, {220, 710, 30}, {60, 700, 20}}, 0, false, false},
			{.Front, .Gloss, {{-60, 645, 0}, {420, 640, 20}, {430, 700, 20}, {-60, 712, 0}}, 0, false, false},
			{.Front, .Grille, {{-60, 220, 0}, {480, 220, 40}, {620, 330, 40}, {560, 400, 40}, {-60, 400, 0}}, 0, false, false},
			{.Rear, .Tail, {{-60, 888, 0}, {900, 878, 10}, {900, 922, 10}, {-60, 930, 0}}, 0, false, false},
			{.Side, .Tail, {{4250, 880, 20}, {4610, 878, 10}, {4610, 922, 10}, {4230, 925, 20}}, 0, false, false},
			{.Rear, .Black, {{-60, 200, 0}, {640, 200, 40}, {700, 380, 60}, {-60, 420, 0}}, 0, false, false},
			{.Side, .Gap, {{1390, 270, 100}, {2345, 270, 10}, {2365, 1360, 20}, {2060, 1350, 200}, {1300, 920, 60}}, 5, true, false},
			{.Side, .Gap, {{2345, 270, 10}, {3010, 280, 110}, {3270, 600, 180}, {3370, 960, 60}, {3060, 1295, 200}, {2365, 1360, 20}}, 5, true, false},
			{.Rear, .Gap, {{-60, 560, 0}, {520, 560, 50}, {640, 870, 40}, {640, 990, 40}, {-60, 1000, 0}}, 5, true, false},
			{.Top, .Gap, {{-60, 130, 0}, {620, 360, 260}, {740, 1080, 60}, {-60, 1110, 0}}, 5, true, false},
		},
	},
	.Taxi = {
		name = "Toyota JPN Taxi", l = 4400, w = 1695, h = 1750, axle = 800, wb = 2750, tyre = 622, rim = 420, track = 1478, style = .Fins,
		side = {{70, 180, 40}, {0, 480, 120}, {45, 790, 110}, {170, 925, 160}, {1010, 1085, 160}, {1640, 1600, 190}, {2350, 1752, 1000}, {3500, 1720, 700}, {4040, 1620, 90}, {4225, 1080, 200}, {4380, 850, 120}, {4400, 480, 80}, {4320, 270, 50}, {3900, 185, 60}, {600, 180, 60}},
		sill_w = 1630, roof_w = 1290, belt = 780, eave = 1650, nose = {1180, 420, 300}, tail = {1330, 280, 220}, roof = {1580, 4180, 1120, 220}, soft = .09, arch = 40,
		seats = {2080, 3280}, mirror = {470, 1040}, plate = {440, 700}, kind = .Trade, handles = {{1900, 960}, {2230, 965}},
		marks = {
			{.Front, .Glass, {{-60, 1100, 0}, {690, 1085, 70}, {570, 1590, 60}, {-60, 1608, 0}}, 0, false, false},
			{.Side, .Glass, {{1190, 1065, 60}, {1960, 1078, 40}, {1990, 1600, 50}, {1680, 1580, 130}}, 0, false, false},
			{.Side, .Tinted, {{2130, 1080, 50}, {3000, 1088, 60}, {3010, 1605, 60}, {2140, 1605, 50}}, 0, false, false},
			{.Side, .Tinted, {{3160, 1095, 50}, {3820, 1110, 90}, {3900, 1500, 130}, {3160, 1590, 60}}, 0, false, false},
			{.Rear, .Tinted, {{-60, 1100, 0}, {590, 1100, 60}, {530, 1580, 60}, {-60, 1590, 0}}, 0, false, false},
			{.Front, .Head, {{470, 700, 40}, {800, 720, 50}, {800, 880, 50}, {480, 850, 40}}, 0, false, false},
			{.Side, .Head, {{30, 720, 20}, {290, 730, 50}, {330, 880, 50}, {60, 860, 30}}, 0, false, false},
			{.Front, .Chrome, {{-60, 690, 0}, {450, 690, 30}, {450, 860, 30}, {-60, 860, 0}}, 12, false, false},
			{.Front, .Grille, {{-60, 690, 0}, {450, 690, 30}, {450, 860, 30}, {-60, 860, 0}}, 0, false, false},
			{.Front, .Grille, {{-60, 270, 0}, {520, 270, 50}, {560, 400, 50}, {-60, 400, 0}}, 0, false, false},
			{.Rear, .Tail, {{590, 750, 40}, {860, 750, 30}, {860, 1050, 30}, {610, 1050, 40}}, 0, false, false},
			{.Side, .Tail, {{4090, 760, 40}, {4410, 750, 20}, {4410, 1050, 20}, {4120, 1050, 30}}, 0, false, false},
			{.Side, .Tail, {{4100, 1040, 10}, {4180, 1040, 10}, {4030, 1540, 10}, {3985, 1540, 10}}, 0, false, false},
			{.Side, .Gap, {{1130, 280, 80}, {2045, 280, 10}, {2055, 1660, 20}, {1640, 1630, 140}, {1130, 1050, 60}}, 5, true, false},
			{.Side, .Gap, {{2045, 280, 10}, {2930, 280, 120}, {3080, 520, 120}, {3085, 1670, 60}, {2055, 1660, 20}}, 5, true, false},
			{.Rear, .Gap, {{-60, 480, 0}, {600, 480, 60}, {600, 1620, 60}, {-60, 1630, 0}}, 5, true, false},
			{.Top, .Gap, {{-60, 140, 0}, {600, 320, 160}, {740, 990, 60}, {-60, 1010, 0}}, 5, true, false},
		},
	},
	.HiAce = {
		name = "Toyota HiAce", l = 4695, w = 1695, h = 1980, axle = 1047, wb = 2570, tyre = 693, rim = 410, track = 1468, style = .Steel,
		side = {{25, 339, 40}, {0, 535, 120}, {36, 817, 200}, {42, 1035, 200}, {90, 1250, 160}, {222, 1363, 90}, {297, 1384, 60}, {890, 1855, 160}, {1210, 1941, 500}, {2218, 1977, 2000}, {4533, 1947, 300}, {4590, 1905, 40}, {4684, 1261, 600}, {4695, 516, 60}, {4680, 339, 40}, {4200, 270, 60}, {700, 270, 60}},
		sill_w = 1640, roof_w = 1420, belt = 1000, eave = 1870, nose = {1380, 260, 220}, tail = {1590, 110, 100}, roof = {780, 4640, 1280, 170}, soft = .08, arch = 55,
		seats = {1560, 2700}, mirror = {520, 1420}, plate = {520, 760}, kind = .Private, handles = {{1470, 1090}, {1830, 1095}},
		marks = {
			{.Front, .Glass, {{-60, 1400, 0}, {730, 1395, 70}, {640, 1840, 70}, {-60, 1858, 0}}, 0, false, false},
			{.Side, .Glass, {{520, 1305, 50}, {1470, 1335, 50}, {1500, 1807, 60}, {960, 1795, 100}}, 0, false, false},
			{.Side, .Tinted, {{1745, 1280, 50}, {2960, 1280, 50}, {2960, 1826, 60}, {1760, 1826, 60}}, 0, false, false},
			{.Side, .Tinted, {{3130, 1280, 50}, {4420, 1285, 60}, {4400, 1826, 70}, {3130, 1826, 60}}, 0, false, false},
			{.Side, .Gap, {{2325, 1280, 0}, {2355, 1280, 0}, {2355, 1826, 0}, {2325, 1826, 0}}, 0, true, false},
			{.Rear, .Tinted, {{-60, 1275, 0}, {680, 1275, 60}, {640, 1800, 60}, {-60, 1810, 0}}, 0, false, false},
			{.Front, .Head, {{520, 817, 40}, {860, 830, 40}, {860, 1032, 50}, {560, 1020, 70}}, 0, false, false},
			{.Side, .Head, {{20, 830, 20}, {230, 850, 50}, {270, 1032, 50}, {30, 1032, 20}}, 0, false, false},
			{.Front, .Grille, {{-60, 850, 0}, {490, 850, 30}, {540, 1000, 40}, {-60, 1000, 0}}, 0, false, false},
			{.Front, .Chrome, {{-60, 915, 0}, {515, 915, 8}, {515, 940, 8}, {-60, 940, 0}}, 0, false, false},
			{.Front, .Grille, {{-60, 420, 0}, {470, 420, 40}, {520, 600, 40}, {-60, 600, 0}}, 0, false, false},
			{.Rear, .Tail, {{700, 723, 30}, {860, 723, 20}, {860, 1231, 20}, {700, 1231, 30}}, 0, false, false},
			{.Side, .Tail, {{4530, 723, 30}, {4700, 723, 10}, {4700, 1231, 10}, {4600, 1231, 30}}, 0, false, false},
			{.Side, .Gap, {{640, 640, 120}, {640, 1050, 160}, {365, 1290, 60}, {880, 1860, 110}, {1610, 1870, 20}, {1610, 400, 40}, {1420, 400, 40}}, 5, true, false},
			{.Side, .Gap, {{1690, 380, 40}, {3000, 380, 60}, {3057, 600, 60}, {3060, 1870, 60}, {1690, 1870, 30}}, 5, true, false},
			{.Side, .Gap, {{3065, 1130, 0}, {4480, 1130, 0}, {4480, 1154, 0}, {3065, 1154, 0}}, 0, true, false},
			{.Rear, .Gap, {{-60, 560, 0}, {690, 560, 50}, {690, 1880, 60}, {-60, 1890, 0}}, 5, true, false},
			{.Front, .Gap, {{-60, 1060, 0}, {800, 1090, 0}, {800, 1096, 0}, {-60, 1066, 0}}, 0, true, false},
		},
	},
	.Jimny = {
		name = "Suzuki Jimny", l = 3215, w = 1475, h = 1725, axle = 560, wb = 2250, tyre = 686, rim = 420, track = 1270, style = .Dark,
		side = {{40, 330, 40}, {0, 540, 50}, {20, 660, 40}, {62, 690, 30}, {66, 990, 50}, {180, 1030, 90}, {990, 1105, 50}, {1310, 1640, 90}, {1700, 1728, 600}, {3050, 1705, 300}, {3155, 1655, 40}, {3208, 1070, 300}, {3215, 500, 50}, {3130, 420, 40}, {2700, 370, 60}, {420, 370, 60}},
		sill_w = 1440, roof_w = 1290, belt = 900, eave = 1645, nose = {1330, 110, 80}, tail = {1400, 70, 60}, roof = {1290, 3190, 1200, 90}, soft = .045, arch = 48,
		seats = {2050, 2820}, mirror = {1360, 1160}, plate = {500, 560}, kind = .Kei, handles = {{2020, 975}},
		marks = {
			{.Front, .Glass, {{-60, 1125, 0}, {630, 1125, 50}, {575, 1625, 50}, {-60, 1630, 0}}, 0, false, false},
			{.Side, .Glass, {{1240, 1092, 40}, {2060, 1092, 40}, {2060, 1600, 50}, {1480, 1600, 60}}, 0, false, false},
			{.Side, .Tinted, {{2300, 1092, 50}, {3040, 1092, 60}, {3010, 1590, 60}, {2300, 1600, 50}}, 0, false, false},
			{.Rear, .Tinted, {{-60, 1100, 0}, {560, 1100, 50}, {540, 1580, 50}, {-60, 1580, 0}}, 0, false, false},
			{.Front, .Head, {{395, 755, 108}, {611, 755, 108}, {611, 971, 108}, {395, 971, 108}}, 0, false, false},
			{.Front, .Amber, {{632, 905, 32}, {700, 905, 32}, {700, 972, 32}, {632, 972, 32}}, 0, false, false},
			{.Front, .Grille, {{-60, 745, 0}, {340, 745, 20}, {340, 965, 20}, {-60, 965, 0}}, 0, false, false},
			{.Front, .Black, {{-60, 715, 0}, {720, 715, 40}, {720, 990, 40}, {-60, 990, 0}}, 0, false, false},
			{.Front, .Black, {{-800, 300, 0}, {800, 300, 0}, {800, 680, 0}, {-800, 680, 0}}, 0, false, false},
			{.Rear, .Black, {{-800, 300, 0}, {800, 300, 0}, {800, 640, 0}, {-800, 640, 0}}, 0, false, false},
			{.Rear, .Tail, {{420, 520, 20}, {700, 520, 20}, {700, 620, 20}, {420, 620, 20}}, 0, false, false},
			{.Side, .Black, {{0, 300, 0}, {240, 300, 0}, {200, 680, 40}, {0, 680, 0}}, 0, false, false},
			{.Side, .Black, {{180, 520, 0}, {940, 520, 0}, {900, 760, 90}, {780, 850, 120}, {340, 850, 120}, {200, 720, 60}}, 0, false, false},
			{.Side, .Black, {{2430, 520, 0}, {3190, 520, 0}, {3170, 720, 60}, {3030, 850, 120}, {2590, 850, 120}, {2470, 760, 90}}, 0, false, false},
			{.Side, .Black, {{900, 360, 0}, {2460, 360, 0}, {2460, 470, 0}, {900, 470, 0}}, 0, false, false},
			{.Side, .Gap, {{1130, 490, 70}, {2150, 490, 70}, {2150, 1660, 60}, {1440, 1660, 70}, {1130, 1100, 50}}, 5, true, false},
			{.Rear, .Gap, {{-60, 660, 0}, {630, 660, 50}, {620, 1640, 60}, {-60, 1640, 0}}, 5, true, false},
			{.Top, .Gap, {{-60, 130, 0}, {600, 130, 60}, {660, 950, 60}, {-60, 960, 0}}, 5, true, false},
		},
	},
	.Bus = {
		name = "Isuzu Erga", l = 10430, w = 2485, h = 2950, axle = 2050, wb = 5300, tyre = 960, rim = 571, track = 2065, style = .Hub,
		side = {{40, 300, 40}, {0, 420, 60}, {0, 1150, 600}, {60, 2350, 400}, {120, 2800, 120}, {330, 2935, 160}, {10240, 2935, 160}, {10410, 2750, 120}, {10430, 900, 400}, {10400, 400, 60}, {9900, 300, 60}, {700, 300, 60}},
		sill_w = 2440, roof_w = 2200, belt = 1100, eave = 2850, nose = {2150, 260, 230}, tail = {2300, 150, 130}, roof = {60, 10380, 2050, 160}, soft = .07, arch = 60,
		seats = {900, 3400}, mirror = {-120, 2150}, plate = {520, 700}, kind = .Trade,
		marks = {
			{.Front, .Lit, {{-820, 2540, 40}, {820, 2540, 40}, {820, 2800, 40}, {-820, 2800, 40}}, 0, false, true},
			{.Front, .Gloss, {{-1300, 2480, 0}, {1300, 2480, 0}, {1130, 2850, 120}, {-1130, 2850, 120}}, 0, false, true},
			{.Front, .Glass, {{-60, 1180, 0}, {1130, 1180, 90}, {1110, 2470, 80}, {-60, 2470, 0}}, 0, false, false},
			{.Side, .Glass, {{560, 1250, 60}, {1230, 1250, 40}, {1230, 2320, 50}, {480, 2320, 70}}, 0, false, false},
			{.Side, .Tinted, {{1560, 1300, 50}, {2960, 1300, 40}, {2960, 2320, 50}, {1560, 2320, 50}}, 0, false, false},
			{.Side, .Tinted, {{3020, 1300, 40}, {4420, 1300, 40}, {4420, 2320, 50}, {3020, 2320, 50}}, 0, false, false},
			{.Side, .Tinted, {{4560, 420, 40}, {5520, 420, 40}, {5520, 2320, 50}, {4560, 2320, 50}}, 0, false, true},
			{.Side, .Tinted, {{400, 420, 40}, {1330, 420, 40}, {1330, 2320, 50}, {400, 2320, 50}}, 0, false, true},
			{.Side, .Tinted, {{4560, 1300, 40}, {5520, 1300, 40}, {5520, 2320, 50}, {4560, 2320, 50}}, 0, false, false},
			{.Side, .Tinted, {{5660, 1300, 40}, {7060, 1300, 40}, {7060, 2320, 50}, {5660, 2320, 50}}, 0, false, false},
			{.Side, .Tinted, {{7120, 1300, 40}, {8520, 1300, 40}, {8520, 2320, 50}, {7120, 2320, 50}}, 0, false, false},
			{.Side, .Tinted, {{8580, 1450, 40}, {9850, 1450, 90}, {9850, 2320, 90}, {8580, 2320, 50}}, 0, false, false},
			{.Side, .Gloss, {{440, 1220, 60}, {10000, 1220, 90}, {10000, 2360, 90}, {400, 2360, 80}}, 0, false, false},
			{.Rear, .Tinted, {{-60, 1650, 0}, {900, 1650, 90}, {880, 2320, 90}, {-60, 2320, 0}}, 0, false, false},
			{.Rear, .Lit, {{-500, 2480, 30}, {500, 2480, 30}, {500, 2680, 30}, {-500, 2680, 30}}, 0, false, true},
			{.Front, .Head, {{800, 690, 24}, {1040, 690, 24}, {1040, 900, 24}, {800, 900, 24}}, 0, false, false},
			{.Front, .Amber, {{1055, 690, 20}, {1190, 690, 20}, {1190, 900, 20}, {1055, 900, 20}}, 0, false, false},
			{.Front, .Silver, {{-1400, 300, 0}, {1400, 300, 0}, {1400, 630, 0}, {-1400, 630, 0}}, 0, false, true},
			{.Rear, .Silver, {{-1400, 300, 0}, {1400, 300, 0}, {1400, 560, 0}, {-1400, 560, 0}}, 0, false, true},
			{.Rear, .Tail, {{980, 800, 20}, {1130, 800, 20}, {1130, 1300, 20}, {980, 1300, 20}}, 0, false, false},
			{.Rear, .Grille, {{-60, 760, 0}, {800, 760, 30}, {800, 1150, 30}, {-60, 1150, 0}}, 0, false, false},
			{.Front, .Livery_B, {{-60, 640, 0}, {700, 900, 500}, {1400, 1120, 0}, {1400, 1180, 0}, {-60, 1180, 0}}, 0, false, false},
			{.Side, .Livery_A, {{0, 300, 0}, {10430, 300, 0}, {10430, 800, 0}, {7000, 800, 900}, {4500, 800, 900}, {0, 800, 0}}, 0, false, false},
			{.Side, .Livery_B, {{0, 800, 0}, {10430, 800, 0}, {10430, 1010, 0}, {0, 1010, 0}}, 0, false, false},
			{.Side, .Livery_A, {{0, 1010, 0}, {10430, 1010, 0}, {10430, 1120, 0}, {0, 1120, 0}}, 0, false, false},
			{.Side, .Livery_B, {{0, 1120, 0}, {10430, 1120, 0}, {10430, 2420, 0}, {0, 2420, 0}}, 0, false, false},
			{.Side, .Livery_A, {{0, 2420, 0}, {10430, 2420, 0}, {10430, 2760, 0}, {0, 2760, 0}}, 0, false, false},
			{.Rear, .Livery_A, {{-1400, 300, 0}, {1400, 300, 0}, {1400, 1400, 0}, {-1400, 1400, 0}}, 0, false, true},
			{.Front, .Livery_A, {{-1400, 300, 0}, {1400, 300, 0}, {1400, 1180, 0}, {-1400, 1180, 0}}, 0, false, true},
		},
	},
}
ENO_ORANGE, ENO_CREAM :: vec3{.90, .35, .13}, vec3{.86, .79, .60}

// New-car colours of Japan by share, as displayed, and how much metal flake is in them.
Paint_Job :: struct { w: f32, c: vec3, flake: f32 }
PAINTS := [?]Paint_Job{{29, {.905, .90, .885}, .12}, {9, {.90, .90, .895}, 0}, {18, {.10, .10, .11}, .25}, {12, {.32, .335, .35}, .7}, {8, {.70, .71, .72}, .85}, {9, {.13, .26, .47}, .55}, {6, {.65, .58, .49}, .5}, {4, {.60, .12, .13}, .4}, {5, {.42, .45, .37}, .1}}
WORK_PAINTS := [?]Paint_Job{{80, {.90, .90, .895}, 0}, {15, {.70, .71, .72}, .8}, {5, {.10, .10, .11}, .2}}

// Which vehicle, in what paint. The mix follows sales figures and what fits the lanes.
vehicle_pick :: proc(g: ^Rng, moving: bool) -> (k: Vehicle, tint: vec3, flake: f32) {
	W := [Vehicle]f32{.N_Box = 27, .Hijet = 7, .Every = 9, .Yaris = 15, .Sienta = 14, .Prius = 9, .Taxi = moving ? 6 : 0, .HiAce = 8, .Jimny = 6, .Bus = moving ? 4 : 0}
	total: f32
	for w in W do total += w
	r := rnd(g) * total
	for w, q in W { k = q; r -= w; if r <= 0 do break }
	jobs := k == .Hijet || k == .Every || k == .HiAce ? WORK_PAINTS[:] : PAINTS[:]
	total = 0
	for j in jobs do total += j.w
	r = rnd(g) * total
	for j in jobs { tint, flake = j.c, j.flake; r -= j.w; if r <= 0 do break }
	#partial switch k {
	case .Taxi: if rnd(g) < .7 { tint, flake = {.09, .10, .17}, .3 } else { tint, flake = {.10, .10, .11}, .2 }
	case .Bus: tint, flake = ENO_CREAM, 0
	}
	return
}

// ---------------------------------------------------------------- the generator
@(private = "file")
look_pen :: proc(k: Look) -> (m: Mat, c: vec3, param: f32, sub: u8, tint: bool) {
	switch k {
	case .Paint: return .Car_Paint, 1, .2, 0, true
	case .Black: return .Plain, {.20, .20, .205}, .62, 0, false
	case .Gloss: return .Car_Paint, {.09, .09, .095}, 0, 1, false
	case .Glass: return .Car_Glass, 1, 0, 0, false
	case .Tinted: return .Car_Glass, 1, 0, 1, false
	case .Gap: return .Plain, {.05, .05, .05}, .9, 0, false
	case .Head: return .Car_Lamp, 1, 0, 0, false
	case .Tail: return .Car_Lamp, {.50, .04, .04}, 0, 1, false
	case .Amber: return .Car_Lamp, {.95, .48, .06}, 0, 2, false
	case .Chrome: return .Brushed, {.86, .87, .88}, .08, 0, false
	case .Silver: return .Car_Paint, {.66, .67, .68}, .8, 1, false
	case .Grille: return .Car_Lamp, {.10, .10, .10}, 0, 3, false
	case .White: return .Car_Paint, {.9, .9, .9}, 0, 1, false
	case .Livery_A: return .Car_Paint, ENO_ORANGE, 0, 1, false
	case .Livery_B: return .Car_Paint, ENO_CREAM, 0, 1, false
	case .Lit: return .Car_Lamp, {.03, .03, .035}, 0, 4, false
	}
	return
}

@(private = "file") M :: f32(.001)

@(private = "file")
wheel_build :: proc(b: ^Builder, s: ^Vehicle_Spec, full: bool) { // centred on the hub, outside towards +x
	R, r, w := s.tyre / 2 * M, s.rim / 2 * M, s.tyre * M * (s.style == .Hub ? .28 : .30)
	h := w / 2
	n := full ? 40 : 14
	pen(b, .Tyre, {.17, .17, .175}, 0)
	lathe(b, {0, 0, 0}, {1, 0, 0}, {{r * .98, h * .62}, {r * 1.02, h * .90}, {(R + r) / 2, h}, {R * .95, h * .92}, {R * .995, h * .70}, {R, h * .3}, {R, -h * .3}, {R * .995, -h * .70}, {R * .95, -h * .92}, {r, -h * .8}}, n, true)
	pen(b, .Plain, {.05, .05, .05}, .9)
	lathe(b, {0, 0, 0}, {1, 0, 0}, {{r * .99, h * .6}, {r * .96, -h * .1}, {0, -h * .1}}, n)
	shiny := vec3{.74, .75, .77}
	if s.style == .Dark do shiny = {.13, .13, .14}
	pen(b, .Car_Paint, shiny, .8, 1)
	lathe(b, {0, 0, 0}, {1, 0, 0}, {{r * 1.03, h * .80}, {r * 1.02, h * .92}, {r * .97, h * .90}, {r * .94, h * .70}, {r * .93, h * .35}}, n, true)
	if !full { lathe(b, {0, 0, 0}, {1, 0, 0}, {{r * .94, h * .55}, {r * .5, h * .7}, {0, h * .7}}, n); return }
	blade :: proc(b: ^Builder, a: f32, r0, r1, w0, w1, x0, x1, th: f32) { // a spoke from the hub to the rim, arched across
		d, t := vec3{0, math.cos(a), math.sin(a)}, vec3{0, -math.sin(a), math.cos(a)}
		N :: 4
		for i in 0 ..< N {
			f, g := f32(i) / N, f32(i + 1) / N
			p, q := d * math.lerp(r0, r1, f) + {math.lerp(x0, x1, f * f), 0, 0}, d * math.lerp(r0, r1, g) + {math.lerp(x0, x1, g * g), 0, 0}
			u, v := t * math.lerp(w0, w1, f), t * math.lerp(w0, w1, g)
			back := vec3{-th, 0, 0}
			nl, nr := linalg.normalize(vec3{1, 0, 0} + t * .5), linalg.normalize(vec3{1, 0, 0} - t * .5)
			forge.quad_n(b, {p - u, p + u, q + v, q - v}, {nr, nl, nl, nr}, {})
			forge.quad_n(b, {p + u, p + u * 1.15 + back, q + v * 1.15 + back, q + v}, {t, t, t, t}, {})
			forge.quad_n(b, {p - u, p - u * 1.15 + back, q - v * 1.15 + back, q - v}, {-t, -t, -t, -t}, {})
		}
	}
	disc :: proc(b: ^Builder, r, x, soft: f32, n: int) { lathe(b, {0, 0, 0}, {1, 0, 0}, {{r, x - soft}, {r * .9, x - soft * .2}, {r * .6, x}, {0, x + soft * .1}}, n, true) }
	switch s.style {
	case .Blades: // ten slim spokes in pairs, brake disc behind
		pen(b, .Brushed, {.42, .41, .40}, .4); lathe(b, {0, 0, 0}, {1, 0, 0}, {{r * .72, h * .02}, {r * .72, h * .08}, {r * .3, h * .08}}, 32)
		pen(b, .Car_Paint, shiny, .9, 1)
		for i in 0 ..< 5 do for q in ([]f32{-.17, .17}) do blade(b, f32(i) * math.TAU / 5 + q, r * .20, r * .96, r * .060, r * .085, h * .62, h * .80, h * .22)
		disc(b, r * .25, h * .70, h * .16, 24)
	case .Cover: // full cover with a ring of slots
		disc(b, r * .95, h * .74, h * .14, 40)
		pen(b, .Plain, {.06, .06, .06}, .8)
		for i in 0 ..< 10 { a := f32(i) * math.TAU / 10; d, t := vec3{0, math.cos(a), math.sin(a)}, vec3{0, -math.sin(a), math.cos(a)}; X := vec3{h * .745, 0, 0}; quad(b, X + d * r * .60 - t * r * .05, X + d * r * .60 + t * r * .05, X - {h * .07, 0, 0} + d * r * .85 + t * r * .11, X - {h * .07, 0, 0} + d * r * .85 - t * r * .11) }
		pen(b, .Brushed, {.8, .8, .82}, .15); disc(b, r * .16, h * .80, h * .05, 20)
	case .Fins:
		disc(b, r * .95, h * .62, h * .10, 40)
		for i in 0 ..< 20 do blade(b, f32(i) * math.TAU / 20, r * .30, r * .93, r * .020, r * .045, h * .78, h * .72, h * .14)
		disc(b, r * .32, h * .82, h * .12, 24)
	case .Steel, .Dark, .Hub: // pressed disc: a raised ring with round holes, bolts and a cap
		x := s.style == .Hub ? h * .30 : h * .45
		lathe(b, {0, 0, 0}, {1, 0, 0}, {{r * .94, x - h * .2}, {r * .80, x}, {r * .62, x + h * .12}, {r * .50, x + h * .02}, {r * .36, x + h * .04}, {r * .30, x + h * .16}, {0, x + h * .18}}, 40, true)
		pen(b, .Plain, {.05, .05, .05}, .9)
		for i in 0 ..< 10 { a := f32(i) * math.TAU / 10; tube(b, {x - h * .02, math.cos(a) * r * .74, math.sin(a) * r * .74}, {x + h * .085, math.cos(a) * r * .74, math.sin(a) * r * .74}, r * .065, r * .065, 10) }
		pen(b, .Brushed, {.55, .55, .56}, .4)
		for i in 0 ..< (s.style == .Hub ? 10 : 4) { a := f32(i) * math.TAU / (s.style == .Hub ? 10 : 4); tube(b, {x, math.cos(a) * r * .43, math.sin(a) * r * .43}, {x + h * .12, math.cos(a) * r * .43, math.sin(a) * r * .43}, r * .045, r * .04, 6) }
		if s.style == .Hub { disc(b, r * .26, x + h * .75, h * .5, 20) }
	}
}

@(private = "file")
body_build :: proc(b: ^Builder, k: Vehicle, lod: int) {
	s := &VEHICLES[k]
	full := k == .Hijet ? f32(3395) : s.l
	Z :: proc(x, l: f32) -> f32 { return (l / 2 - x) * M }
	to :: proc(p: []vec3, v: forge.View, l: f32) -> []vec2 {
		q := make([]vec3, len(p), context.temp_allocator)
		for e, i in p do q[i] = {v == .Side ? Z(e.x, l) : e.x * M, v == .Top ? Z(e.y, l) : e.y * M, e.z * M}
		return forge.outline(q)
	}
	ends :: proc(n, t: [2]f32, z0, z1, hw, r0, r1: f32) -> []vec2 { // plan outline: half width and set-back of either end
		return forge.outline({{n.x, z1, r0}, {hw, z1 - n.y, r0}, {hw, z0 + t.y, r1}, {t.x, z0, r1}, {-t.x, z0, r1}, {-hw, z0 + t.y, r1}, {-hw, z1 - n.y, r0}, {-n.x, z1, r0}})
	}
	hw, z1, z0 := s.w / 2 * M, Z(0, full), Z(s.l, full)
	cowl := s.belt * M // the roof's plan takes over from the foot of the windscreen up
	for q in s.marks do if q.view == .Front && q.look == .Glass { cowl = max(cowl, q.pts[0].y * M); break }
	c := forge.Coach {
		side = to(s.side, .Side, full), y0 = cowl, y1 = s.eave * M, soft = s.soft, flare = .012,
		waist = ends({s.nose[0] / 2, s.nose[1]} * M, {s.tail[0] / 2, s.tail[1]} * M, z0, z1, hw, s.nose[2] * M, s.tail[2] * M),
		roof = ends({s.roof[2] / 2, s.roof[3]} * M, {s.roof[2] / 2, s.roof[3]} * M, Z(s.roof[1], full) - .03, Z(s.roof[0], full) + .06, hw, s.roof[3] * M, s.roof[3] * M),
		lo = {-hw, .1, z0}, hi = {hw, s.h * M, z1},
	}
	{ // front view: sills tucked in, widest below the windows, leaning in towards an arched roof
		a, w, r := s.sill_w / 2 * M, hw, s.roof_w / 2 * M
		y0 := c.lo.y
		half := [?]vec3{{a, y0, .06}, {w, s.belt * M * .72, .5}, {w, s.belt * M, .5}, {w - (w - r) * .22, math.lerp(s.belt, s.eave, f32(.32)) * M, .5}, {r, s.eave * M, .11}, {r * .5, s.h * M - .008, 2}}
		q: [12]vec3
		for p, i in half { q[i] = p; q[11 - i] = {-p.x, p.y, p.z} }
		c.front = forge.outline(q[:])
	}
	mid := (s.belt * .55 + s.h * .12) * M
	c.in_lo, c.in_hi = {-hw * .55, mid, z0 + (k == .Bus ? .6 : .55)}, {hw * .55, s.belt * M * .95, z1 - (k == .Bus ? .6 : .75)}
	c.in_lo.z = min(c.in_lo.z, c.in_hi.z - .05)
	R := s.tyre / 2 * M
	A := R + s.arch * M
	ax := [2]f32{Z(s.axle, full), Z(s.axle + s.wb, full)}
	arches := []vec3{{ax[0], R, A}, {ax[1], R, A}}
	c.arches = k == .Hijet ? arches[:1] : arches

	cuts := make([dynamic]forge.Cut, context.temp_allocator)
	for a in c.arches {
		ring := make([]vec2, 40, context.temp_allocator)
		for &p, i in ring { t := f32(i) / 40 * math.TAU; p = {a.x + math.cos(t) * a.z, a.y + math.sin(t) * a.z} }
		append(&cuts, forge.Cut{view = .Side, shape = ring, hole = true})
	}
	for &q in s.marks {
		m, col, param, sub, tint := look_pen(q.look)
		shape := to(q.pts, q.view, full)
		if q.look == .Glass || q.look == .Tinted {
			append(&cuts, forge.Cut{view = q.view, shape = shape, line = .011, mat = .Plain, col = {.06, .06, .062}, param = .5, fine = true})
			// what the glass shader needs of the cabin: height of the seats' foot and top, where the seat backs stand, half width
			col = {(s.belt * M - .55) / 3, (Z(s.seats[0], full) + 6) / 12, (Z(s.seats[1], full) + 6) / 12}
			param = hw / 1.5
		}
		append(&cuts, forge.Cut{q.view, shape, q.line * M, false, m, col, param, sub, tint, 1, q.one, q.fine})
	}
	cells := [VEHICLE_LODS]f32{.050, .105, .23, .42}
	cell := cells[lod] * (k == .Bus ? 2 : 1)
	pen(b, .Car_Paint, 1, .2, 0, true)
	forge.coach(b, &c, cuts[:], cell, lod < 2)

	side_x :: proc(c: ^forge.Coach, y, z: f32) -> f32 { x := c.hi.x + .05; for _ in 0 ..< 30 { d := forge.coach_sdf(c, {x, y, z}); if d < .0005 do break; x -= max(d * .9, .0004); if x < .1 do break }; return x }
	if lod < 3 do for a in c.arches do for sx in ([]f32{-1, 1}) { // wheel housings
		pen(b, .Plain, {.05, .05, .05}, .95)
		N := lod == 0 ? 20 : 8
		for i in 0 ..< N {
			t0, t1 := math.lerp(f32(-.25), math.PI + .25, f32(i) / f32(N)), math.lerp(f32(-.25), math.PI + .25, f32(i + 1) / f32(N))
			p, q := vec3{0, a.y + math.sin(t0) * a.z, clamp(a.x + math.cos(t0) * a.z, z0 + .05, z1 - .05)}, vec3{0, a.y + math.sin(t1) * a.z, clamp(a.x + math.cos(t1) * a.z, z0 + .05, z1 - .05)}
			op, oq, n := vec3{sx * (side_x(&c, max(p.y, a.y + .05), p.z) - .015), 0, 0}, vec3{sx * (side_x(&c, max(q.y, a.y + .05), q.z) - .015), 0, 0}, vec3{sx * (hw - .34), 0, 0}
			quad(b, p + op, q + oq, q + n, p + n)
			quad(b, p + n, q + n, {n.x, a.y, a.x}, {n.x, a.y, a.x})
		}
	}
	if lod >= 2 do for z in ax do for sx in ([]f32{-1, 1}) { // from afar the wheels are part of the body
		b.xf = translate({sx * (s.track / 2 * M), R, z}) * rot_y(sx > 0 ? 0 : math.PI)
		if lod == 2 do wheel_build(b, s, false)
		else { pen(b, .Tyre, {.17, .17, .175}, 0); tube(b, {-.09, 0, 0}, {.09, 0, 0}, R, R, 10); pen(b, .Brushed, {.55, .56, .57}, .4); tube(b, {.08, 0, 0}, {.095, 0, 0}, s.rim / 2 * M, s.rim / 2 * M, 8) }
		b.xf = 1
	}
	if k == .Hijet { // ladder frame, bed with drop gates, ribs and hooks
		x0, x1 := Z(1400, full), Z(3380, full)
		pen(b, .Plain, {.07, .07, .075}, .8)
		for sx in ([]f32{-.36, .36}) do box2(b, {sx - .03, .40, x1 + .05}, {sx + .03, .52, x0 + .2})
		box2(b, {-.62, .40, ax[1] - .05}, {.62, R + .05, ax[1] + .05})
		pen(b, .Car_Paint, 1, .2, 0, true)
		t :: f32(.028)
		box2(b, {-hw, .60, x1}, {hw, .665, x0})
		for sx in ([]f32{-1, 1}) { box2(b, {sx * hw - (sx > 0 ? t : 0), .60, x1}, {sx * hw + (sx > 0 ? 0 : t), .945, x0}) }
		box2(b, {-hw, .60, x1 - .001}, {hw, .945, x1 + t}); box2(b, {-hw, .60, x0 - t}, {hw, 1.0, x0})
		if lod < 2 {
			for sx in ([]f32{-1, 1}) do for i in 0 ..= 6 { z := math.lerp(x0 - .1, x1 + .1, f32(i) / 6); forge.rbox(b, {sx * (hw + .004), .775, z}, {.008, .13, .022}, .006) }
			for i in -2 ..= 2 do forge.rbox(b, {f32(i) * .29, .775, x1 - .006}, {.022, .13, .008}, .006)
			pen(b, .Car_Paint, 1, .2, 0, true)
			for sx in ([]f32{-1, 1}) do rod(b, {sx * .60, 1.0, x0 - .02}, {sx * .60, 1.62, x0 - .02}, .016)
			rod(b, {-.60, 1.62, x0 - .02}, {.60, 1.62, x0 - .02}, .016); rod(b, {-.60, 1.32, x0 - .02}, {.60, 1.32, x0 - .02}, .012)
			pen(b, .Plain, {.05, .05, .05}, .9)
			for sx in ([]f32{-1, 1}) do box2(b, {sx * .52 - .12, .30, ax[1] - A - .06}, {sx * .52 + .12, .60, ax[1] - A - .05})
		}
		for sx in ([]f32{-1, 1}) { m, col, param, sub, _ := look_pen(.Tail); pen(b, m, col, param, sub); box2(b, {sx * .60 - .10, .46, x1 - .012}, {sx * .60 + .10, .56, x1 + .02}) }
	}
	if lod > 1 do return

	// the small parts that make it read as a car
	black, body := vec3{.09, .09, .095}, vec3(1)
	work := k == .Hijet || k == .Every || k == .Jimny || k == .HiAce
	mx, my := Z(s.mirror[0], full), s.mirror[1] * M
	for sx in ([]f32{-1, 1}) {
		if k == .Bus { // mirrors on arms
			pen(b, .Plain, {.75, .75, .76}, .4)
			pipe(b, {{sx * 1.10, 2.62, z1 - .10}, {sx * 1.28, 2.60, z1 + .16}, {sx * 1.34, 2.45, z1 + .22}}, .016)
			pen(b, .Plain, black, .5); loft(b, {{{sx * 1.34, 1.98, z1 + .22}, {.07, .03}}, {{sx * 1.34, 2.05, z1 + .22}, {.10, .05}}, {{sx * 1.34, 2.38, z1 + .22}, {.10, .05}}, {{sx * 1.34, 2.45, z1 + .22}, {.07, .03}}}, 16, 4)
			continue
		}
		x := k == .Taxi ? hw * .80 : side_x(&c, my - .05, mx)
		if work do pen(b, .Plain, black, .45)
		else do pen(b, .Car_Paint, body, .2, 0, !work)
		o := k == .Taxi ? vec3{sx * (x + .06), my + .10, mx} : vec3{sx * (x + .125), my + .02, mx}
		e := k == .Taxi ? vec2{.075, .05} : work && k != .Jimny ? vec2{.085, .045} : vec2{.115, .06}
		y := work ? f32(.105) : .075
		loft(b, {{o - {0, y, 0}, e * .55}, {o - {0, y * .8, 0}, e * .92}, {o, e}, {o + {0, y * .7, 0}, e * .95}, {o + {0, y, 0}, e * .6}}, 18, 3)
		pen(b, .Plain, black, .5)
		if k == .Taxi do rod(b, {sx * x, my - .06, mx}, o - {0, .05, 0}, .014)
		else do box_line(b, {sx * (x - .01), my - .05, mx}, o - {sx * .05, .045, 0}, .035)
		pen(b, .Brushed, {.80, .84, .88}, .04); box(b, o - {0, 0, e.y * .97}, {e.x * .82, y * .72, .004})
	}
	for h in s.handles do for sx in ([]f32{-1, 1}) {
		z, y := Z(h.x, full), h.y * M
		x := side_x(&c, y, z)
		if work do pen(b, .Plain, black, .5)
		else do pen(b, .Car_Paint, body, .2, 0, true)
		loft(b, {{{sx * (x + .018), y - .013, z}, {.008, .085}}, {{sx * (x + .022), y, z}, {.014, .095}}, {{sx * (x + .018), y + .013, z}, {.008, .085}}}, 12, 3)
	}
	if lod == 0 { // wipers lie on the windscreen
		pen(b, .Plain, black, .6)
		y: f32 = k == .Bus ? 1.24 : 0
		if y == 0 { for q in s.marks do if q.view == .Front && q.look == .Glass { y = q.pts[0].y * M + .03; break } }
		front_z :: proc(c: ^forge.Coach, x, y: f32) -> f32 { z := c.hi.z + .02; for _ in 0 ..< 60 { d := forge.coach_sdf(c, {x, y, z}); if d < .0006 do break; z -= max(d * .8, .0005) }; return z }
		for q in ([]f32{-1, 1}) {
			w := hw * .78
			a := vec3{q > 0 ? w * .62 : -w * .10, y, 0}; e := vec3{q > 0 ? w * .02 : -w * .80, y + .05, 0}
			a.z = front_z(&c, a.x, a.y) + .012; e.z = front_z(&c, e.x, e.y) + .012
			rod(b, a, e, .006, 5)
		}
	}
	// number plates, front and rear
	big: f32 = k == .Bus ? 1.33 : 1
	keys := [Plate]string{.Kei = "plate_kei", .Private = "plate_private", .Trade = "plate_trade", .Kei_Cargo = "plate_keicargo"}
	uv := sign_uv(keys[s.kind])
	uv.z = uv.x + (uv.z - uv.x) / PLATES
	reach :: proc(c: ^forge.Coach, y, dir: f32) -> f32 { z: f32 = dir > 0 ? c.hi.z + .02 : c.lo.z - .02; for _ in 0 ..< 60 { d := min(forge.coach_sdf(c, {0, y, z}), forge.coach_sdf(c, {0, y + .07, z}), forge.coach_sdf(c, {0, y - .07, z})); if d < .0006 do break; z -= dir * max(d * .8, .0005) }; return z }
	for d, i in ([]f32{1, -1}) {
		y := s.plate[i] * M
		z := k == .Hijet && i == 1 ? Z(3395, full) - .005 : reach(&c, y, d) + d * .012
		pen(b, .Plain, {.55, .55, .56}, .4); forge.rbox(b, {0, y, z - d * .005}, {.169 * big, .087 * big, .004}, .003)
		pen(b, .Sign, 1, .10, 4); forge.panel(b, {0, y, z + d * .001}, {d * .165 * big, 0, 0}, {0, .0825 * big, 0}, uv)
	}
	if k == .Taxi { // lamp on the roof
		pen(b, .Sign, 1, .9); zt := Z(2050, full)
		forge.panel(b, {0, 1.835, zt + .062}, {.17, 0, 0}, {0, .055, 0}, sign_uv("taxi")); forge.panel(b, {0, 1.835, zt - .062}, {-.17, 0, 0}, {0, .055, 0}, sign_uv("taxi"))
		pen(b, .Car_Lamp, {.95, .95, .90}, 0, 5); forge.rbox(b, {0, 1.832, zt}, {.18, .062, .058}, .03)
	}
	if k == .Bus { // air conditioner, lettering
		pen(b, .Car_Paint, ENO_CREAM, 0, 1); za := Z(4000, full)
		forge.rbox(b, {0, 2.96, za}, {.85, .11, 1.25}, .09)
		z := reach(&c, 1.02, 1) + .012
		pen(b, .Sign, 1, .2); forge.panel(b, {0, 1.03, z}, {.12, 0, 0}, {0, .12, 0}, sign_uv("busmark"))
		forge.panel(b, {.02, 2.67, reach(&c, 2.67, 1) + .02}, {.76, 0, 0}, {0, .12, 0}, sign_uv("busdest"))
		for sx in ([]f32{-1, 1}) { x := side_x(&c, .92, Z(6300, full)) + .006; forge.panel(b, {sx * x, .905, Z(6300, full)}, {0, 0, -sx * .55}, {0, .085, 0}, sign_uv("busname")) }
	}
	if k == .Jimny { // spare wheel on the tailgate
		b.xf = translate({0, .90, Z(3215, full) - .10}) * rot_y(math.PI / 2)
		wheel_build(b, s, lod == 0)
		b.xf = 1
	}

}

PLATES :: 8 // pictures of each kind, side by side
vehicle_signs :: proc() {
	A := &signs
	WHITE_, GREEN_, YELLOW_, BLACK_ := vec3{.94, .94, .92}, vec3{.03, .30, .16}, vec3{.93, .77, .05}, vec3{.06, .06, .06}
	KANA := [?]string{"さ", "す", "せ", "ち", "に", "ぬ", "ほ", "む"}
	TRADE := [?]string{"あ", "い", "う", "え", "か", "き", "く", "け"}
	BG, FG := [4]vec3{YELLOW_, WHITE_, GREEN_, YELLOW_}, [4]vec3{BLACK_, GREEN_, WHITE_, BLACK_}
	CLASS := [4]string{"58", "50", "20", "48"}
	for key, t in ([]string{"plate_kei", "plate_private", "plate_trade", "plate_keicargo"}) {
		bg, fg := BG[t], FG[t]
		forge.cell(A, key, 132 * PLATES, 66)
		for i in 0 ..< PLATES {
			x := i * 132
			h := hash1(i * 7 + t * 31 + 5)
			forge.fill(A, x, 0, x + 132, 66, bg)
			place := i < 4 ? "湘南" : "横浜"
			forge.text(A, fmt.tprintf("%s %s%d", place, CLASS[t], i % 3), f32(x) + 66, 14, 19, fg)
			forge.text(A, t != 2 ? KANA[i] : TRADE[i], f32(x) + 14, 44, 16, fg)
			n := 1000 + int(h * 8999)
			forge.text(A, fmt.tprintf("%02d-%02d", n / 100, n % 100), f32(x) + 76, 44, 38, fg, 104)
		}
	}
	forge.cell(A, "taxi", 136, 44); forge.fill(A, 0, 0, 136, 44, {.96, .95, .88}); forge.text(A, "TAXI", 68, 23, 34, {.08, .10, .30})
	forge.cell(A, "busmark", 96, 96); forge.disc(A, 48, 48, 46, {.12, .11, .10}); forge.disc(A, 48, 48, 42, {.93, .90, .80}, 4); forge.text(A, "江", 48, 48, 52, {.93, .90, .80})
	forge.cell(A, "busdest", 480, 76); forge.fill(A, 0, 0, 480, 76, {.02, .02, .02}); forge.text(A, "鎌倉駅", 300, 38, 58, {1, .56, .10}); forge.text(A, "江ノ島", 80, 22, 22, {1, .56, .10}); forge.text(A, "長谷", 80, 54, 22, {1, .56, .10})
	forge.cell(A, "busname", 330, 51); forge.fill(A, 0, 0, 330, 51, ENO_CREAM); forge.text(A, "江ノ電バス", 165, 26, 40, {.10, .09, .08})
}

vehicles_build :: proc(b: ^Builder) {
	Task :: struct { b: Builder, k: Vehicle, lod: int } // lod VEHICLE_LODS: the wheel
	jobs: [len(Vehicle) * (VEHICLE_LODS + 1)]Task
	for k in Vehicle do for l in 0 ..= VEHICLE_LODS do jobs[int(k) + l * len(Vehicle)] = {builder_make(), k, l}
	Share :: struct { jobs: []Task, next: int }
	share := Share{jobs = jobs[:]}
	work :: proc(raw: rawptr) {
		s := (^Share)(raw)
		for { i := sync.atomic_add(&s.next, 1); if i >= len(s.jobs) do return; j := &s.jobs[i]; if j.lod == VEHICLE_LODS do wheel_build(&j.b, &VEHICLES[j.k], true); else do body_build(&j.b, j.k, j.lod); free_all(context.temp_allocator) }
	}
	th: [8]^thread.Thread
	for &t in th do t = thread.create_and_start_with_data(&share, work)
	for t in th { thread.join(t); thread.destroy(t) }
	for &j in jobs {
		s := &VEHICLES[j.k]
		v := &models.vehicle[j.k]
		m := mesh_begin(b)
		forge.append_builder(b, &j.b)
		builder_free(&j.b)
		l := (j.k == .Hijet ? 3395 : s.l) * M
		if j.lod < VEHICLE_LODS { // it stands in its own shade: a soft patch on the road under the body
			pen(b, .Glass, 0, 0, 3)
			e, g := s.w / 2 * M + .30, l / 2 + .30
			forge.quad_n(b, {{-e, .012, -g}, {e, .012, -g}, {e, .012, g}, {-e, .012, g}}, vec3{0, 1, 0}, {{-e, -g}, {e, -g}, {e, g}, {-e, g}})
			for i in len(b.v) - 4 ..< len(b.v) do b.v[i].col = {u8(e * 80), u8(g * 40), 0, 255}
		}
		mesh_end(b, &m, j.lod == VEHICLE_LODS ? s.tyre * M : l / 2 + 1)
		if j.lod == VEHICLE_LODS do v.wheel = m
		else do v.lod[j.lod] = m
		v.axle = {l / 2 - s.axle * M, l / 2 - (s.axle + s.wb) * M}
		v.r, v.track, v.len, v.h = s.tyre / 2 * M, s.track * M, l, s.h * M
	}
	{ // light of the headlamps on the road, and a surfboard for the roof
		m := mesh_begin(b)
		pen(b, .Glass, 0, 0, 4)
		forge.quad_n(b, {{-3, .03, 0}, {3, .03, 0}, {3, .03, 17}, {-3, .03, 17}}, vec3{0, 1, 0}, {{-1, 0}, {1, 0}, {1, 1}, {-1, 1}})
		mesh_end(b, &m, 18); models.beam = m
		m = mesh_begin(b)
		pen(b, .Plain, {.09, .09, .095}, .5)
		for z in ([]f32{-.55, .55}) { rod(b, {-.68, 0, z}, {.40, 0, z}, .016); for x in ([]f32{-.68, .40}) do rod(b, {x, 0, z}, {x + (x < 0 ? -.03 : .03), -.10, z}, .014) }
		pen(b, .Car_Paint, 1, 0, 1, true)
		loft(b, {{{0, .02, 0}, {.10, .85}}, {{0, .02, 0}, {.25, 1.28}}, {{0, .045, 0}, {.27, 1.32}}, {{0, .07, 0}, {.22, 1.20}}}, 36, 2.1)
		pen(b, .Plain, {.08, .08, .08}, .7)
		for sx in ([]f32{-1, 0, 1}) do quad(b, {sx * .13, .06, -1.0}, {sx * .13, .06, -.82}, {sx * .15, .19, -1.02}, {sx * .15, .19, -1.08})
		mesh_end(b, &m, 1.6); models.board = m
	}
}

// One vehicle at the detail its size on the screen deserves. lamps < 0: parked, nobody inside.
vehicle_draw :: proc(k: Vehicle, m: mat4, eye: vec3, tint: vec3, flake, lamps: f32, brake: bool, id: int, roll: f32 = 0, steer: f32 = 0) {
	v := &models.vehicle[k]
	d := linalg.length(vec3{m[0, 3], m[1, 3], m[2, 3]} - eye) * view.fov / .9
	big: f32 = k == .Bus ? 1.8 : 1
	l := d < 15 * big ? 0 : d < 42 * big ? 1 : d < 110 * big ? 2 : 3
	f := linalg.normalize(vec3{m[0, 2], 0, m[2, 2]}) * f32(1 + id % PLATES) // the plate's number rides on the length
	par := vec4{lamps, (brake ? 1 : 0) + clamp(flake, 0, .95), f.x, f.z}
	push_draw(v.lod[l], m, tint, par, l < 3 || d < 130)
	if l < 2 do for a, i in v.axle do for sx in ([]f32{-1, 1}) {
		w := translate({sx * v.track / 2, v.r, a}) * rot_y((sx > 0 ? 0 : math.PI) + (i == 0 ? steer : 0)) * rot_x(roll * sx)
		push_draw(v.wheel, m * w, 1, par, l == 0)
	}
}

models_wheel :: proc(k: Vehicle) -> f32 { return VEHICLES[k].tyre / 2 * M }

// A sheet for looking at vehicles: `--lineup=9` shows all, 19 the first from both ends, 29 the second, and so on.
vehicle_lineup :: proc(eye: vec3) {
	page := opts.lineup / 10
	g := Rng{7}
	for k, i in Vehicle {
		if page > 0 && i != page - 1 do continue
		_, tint, flake := vehicle_pick(&g, true)
		#partial switch k { case .Taxi: tint = {.09, .10, .17}; case .Bus: tint = ENO_CREAM; case .Jimny: tint, flake = {.42, .45, .37}, .1; case .Prius: tint, flake = {.60, .12, .13}, .4; case .Hijet, .Every, .N_Box: tint, flake = {.905, .90, .885}, .12; case .Sienta: tint, flake = {.65, .58, .49}, .5 }
		if page == 0 { push_vehicle_row(k, i, tint, flake, eye); continue }
		n := k == .Bus ? f32(2.3) : 1
		for q in 0 ..< 2 do vehicle_draw(k, frame_mat(LINE_O + {(f32(q) - .5) * 3.5 * n, 0, k == .Bus ? -9 : 0}, {q == 0 ? f32(-.62) : .55, 0, q == 0 ? .78 : -.83}, {0, 1, 0}), eye, tint, flake, q == 0 ? 0 : -1, q == 0, i * 3)
	}
}
@(private = "file")
push_vehicle_row :: proc(k: Vehicle, i: int, tint: vec3, flake: f32, eye: vec3) {
	row := i / 5
	vehicle_draw(k, frame_mat(LINE_O + {(f32(i % 5) - 2) * 2.7, f32(row) * 1.2, -4 - f32(row) * 7}, {-.45, 0, .9}, {0, 1, 0}), eye, tint, flake, -1, false, i)
}
