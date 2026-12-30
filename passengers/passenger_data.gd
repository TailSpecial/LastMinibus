class_name PassengerData
extends Resource
## Data definition for roadside passengers (Section 15).
## Frozen shared contract between WORLD/PASSENGERS, CONTENT, and UI.

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var behavior_id: StringName = &""
@export var coat_color: Color = Color(0.5, 0.45, 0.4)
@export var hat_color: Color = Color(0.3, 0.25, 0.25)
@export var greeting_line: String = ""
@export var boarding_line: String = ""
@export var dropoff_line: String = ""
@export var desired_ride_distance_m: float = 1200.0
@export var reward_rubles: int = 150
@export var reward_item_id: StringName = &""
@export var tick_interval_sec: float = 18.0
