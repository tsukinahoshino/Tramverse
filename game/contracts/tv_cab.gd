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
