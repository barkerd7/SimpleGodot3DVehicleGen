@tool
class_name VGInteriorSpec
extends Resource
## Interior architecture configuration.

enum DashboardType { TWIN_COWL, FLAT_TOP, WRAP_AROUND, UTILITARIAN }
enum SeatStyle { BUCKET, SPORT_BUCKET, BENCH, CAPTAIN }
enum Transmission { AUTOMATIC, MANUAL, COLUMN }
enum Upholstery { CLOTH, VINYL, LEATHER }

@export var dashboard_type: DashboardType = DashboardType.TWIN_COWL
@export var front_seat_style: SeatStyle = SeatStyle.BUCKET
@export var rear_seat_style: SeatStyle = SeatStyle.BENCH
@export_range(0, 3, 1) var seat_rows: int = 2
@export var transmission: Transmission = Transmission.AUTOMATIC
@export var center_console: bool = true
@export var steering_spokes: int = 3
@export_range(0.33, 0.42, 0.005, "suffix:m") var steering_wheel_diameter: float = 0.37
@export var left_hand_drive: bool = true
@export var upholstery: Upholstery = Upholstery.CLOTH
@export var headrests: bool = true
@export var seatbelts: bool = true
@export var rear_parcel_shelf: bool = true
## Seat H-point height above the floor (m). Lower in sports cars, higher in trucks.
@export_range(0.15, 0.45, 0.005, "suffix:m") var seat_height: float = 0.27
@export var radio: bool = true
@export var glovebox: bool = true
