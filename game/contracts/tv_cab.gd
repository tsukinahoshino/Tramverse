@abstract
class_name TvCab
extends Node3D
## Bedienbarer Fahrerstand des Spielers: Pult, Touchflächen und Tasten aus dem Fahrerstandsprofil. Lieferant: Agent B.
## Rolle A hängt ihn mit TvRenderApi.set_cab() an das Fahrzeug, F leitet command_changed an die Simulation weiter.

@warning_ignore("unused_signal")
signal command_changed(command: TvDriveCommand)

## Anzeigen und Hebel auf den Zustand stellen, einmal je Bild.
@abstract func show_state(state: TvVehicleState) -> void
## Halt, Geschwindigkeit und Weiche voraus anzeigen, einmal je Bild. null blendet sie aus.
@abstract func show_guidance(guidance: TvGuidance, service_second: float) -> void
## Größe der Bedienflächen (1.0 normal) und Seite des Fahrhebels.
@abstract func set_layout(scale_factor: float, lever_left: bool) -> void
## Touchflächen und Anzeigen ein- oder ausblenden, das Pult bleibt.
@abstract func set_overlay(shown: bool) -> void
## Bild des Bordgeräts (IBIS) am Pult, Seitenverhältnis 16:9. null baut das Gerät ab.
@abstract func show_device(picture: Texture2D) -> void
## Ecken des Bordgeräts im Raum der Szene, links oben beginnend im Uhrzeigersinn. Leer ohne Gerät.
@abstract func device_corners() -> PackedVector3Array
## Bild des Außenspiegels für die Abfertigung, null blendet es aus.
@abstract func show_mirror(picture: Texture2D) -> void
## Totmann und Türen bedienen sich je nach Regel anders.
@abstract func set_rules(rules: TvOperationRules) -> void
## Alles aus: Batterie, Fahrerstand, Stromabnehmer, Fahrtrichtung. Feststellbremse an. So steht ein Wagen in der Halle.
@abstract func shut_down() -> void
## Hebt das Bedienelement einer Funktion hervor und schreibt label mit seiner Taste darüber. Leere Funktion: nichts hervorheben.
@abstract func point_at(function: StringName, label: String) -> void
## Betätigt das Bedienelement einer Funktion einmal so, wie es der Spieler antippen würde.
@abstract func operate(function: StringName) -> void
