class_name TvSun
extends RefCounted
## Sonnenstand für Licht und Menü. Näherung nach NOAA, für die Darstellung genau genug (deutlich unter einem Grad).


## Ort (Breite, Länge) zu UTM-Koordinaten der Zone 33 (EPSG 25833). Grob, nur für das Licht.
static func place(easting_m: float, northing_m: float) -> Vector2:
	var lat := northing_m / 111132.0
	return Vector2(lat, 15.0 + (easting_m - 500000.0) / (111320.0 * cos(deg_to_rad(lat))))


## Abstand der mitteleuropäischen Ortszeit zur Weltzeit in Stunden, mit Sommerzeit.
static func utc_offset_h(date: String) -> int:
	var month := date.substr(5, 2).to_int()
	if month < 3 or month > 10:
		return 1
	if month > 3 and month < 10:
		return 2
	# Umstellung am letzten Sonntag im März und im Oktober; beide Monate haben 31 Tage.
	var weekday: int = Time.get_datetime_dict_from_datetime_string(date.substr(0, 8) + "31", true).weekday
	var after := date.substr(8, 2).to_int() >= 31 - weekday
	return 2 if after == (month == 3) else 1


## (Höhe, Azimut) der Sonne in Grad. second zählt ab Beginn des Betriebstags in Ortszeit.
static func position(date: String, second: float, lat: float, lon: float) -> Vector2:
	var unix := Time.get_unix_time_from_datetime_string(date) + second - utc_offset_h(date) * 3600.0
	var days := unix / 86400.0 + 2440587.5 - 2451545.0
	var anomaly := deg_to_rad(fposmod(357.529 + 0.98560028 * days, 360.0))
	var mean := fposmod(280.459 + 0.98564736 * days, 360.0)
	var longitude := deg_to_rad(fposmod(mean + 1.915 * sin(anomaly) + 0.020 * sin(2.0 * anomaly), 360.0))
	var tilt := deg_to_rad(23.439 - 0.00000036 * days)
	var ascension := atan2(cos(tilt) * sin(longitude), cos(longitude))
	var declination := asin(sin(tilt) * sin(longitude))
	var sidereal := deg_to_rad(fposmod(18.697374558 + 24.06570982441908 * days, 24.0) * 15.0 + lon)
	var hour := sidereal - ascension
	var phi := deg_to_rad(lat)
	var elevation := asin(sin(phi) * sin(declination) + cos(phi) * cos(declination) * cos(hour))
	var azimuth := atan2(-sin(hour), tan(declination) * cos(phi) - sin(phi) * cos(hour))
	return Vector2(rad_to_deg(elevation), fposmod(rad_to_deg(azimuth), 360.0))


## Erste Sekunde am Nachmittag oder Abend, in der die Sonne unter elevation steht.
static func evening_s(date: String, lat: float, lon: float, elevation: float) -> int:
	var second := 12 * 3600
	while second < 24 * 3600 and position(date, second, lat, lon).x >= elevation:
		second += 300
	return second
