# Studio 2.9.1.70, Preset::filament_options and filament_options_with_variant.
# Only these material settings grow with slot count. Machine/process vectors can
# coincidentally have the same length, particularly in single-spool projects.
VARIANT = set("""
filament_adaptive_volumetric_speed filament_bridge_speed filament_cooling_before_tower
filament_deretraction_speed filament_enable_overhang_speed filament_extruder_variant
filament_flow_ratio filament_flush_temp filament_flush_temp_fast filament_flush_volumetric_speed
filament_long_retractions_when_cut filament_max_volumetric_speed filament_overhang_1_4_speed
filament_overhang_2_4_speed filament_overhang_3_4_speed filament_overhang_4_4_speed
filament_overhang_totally_speed filament_pre_cooling_temperature filament_pre_cooling_temperature_nc
filament_preheat_temperature_delta filament_ramming_travel_time filament_ramming_travel_time_nc
filament_ramming_volumetric_speed filament_ramming_volumetric_speed_nc filament_retract_before_wipe
filament_retract_length_nc filament_retract_length_toolchange filament_retract_restart_extra
filament_retract_restart_extra_toolchange filament_retract_when_changing_layer
filament_retraction_distances_when_cut filament_retraction_length filament_retraction_minimum_travel
filament_retraction_speed filament_wipe filament_wipe_distance filament_z_hop filament_z_hop_types
long_retractions_when_ec nozzle_temperature nozzle_temperature_initial_layer
override_process_overhang_speed retraction_distances_when_ec slow_down_min_speed
volumetric_speed_coefficients
""".split())

PER_SLOT = set("""
activate_air_filtration additional_cooling_fan_speed additional_fan_full_speed_layer
chamber_temperatures circle_compensation_speed close_additional_fan_first_x_layers
close_fan_the_first_x_layers close_optional_fan_first_x_layers compatible_printers_condition
compatible_prints_condition complete_print_exhaust_fan_speed cool_plate_temp
cool_plate_temp_initial_layer cooling_perimeter_transition_distance cooling_slowdown_logic
counter_coef_1 counter_coef_2 counter_coef_3 counter_limit_max counter_limit_min diameter_limit
during_print_exhaust_fan_speed enable_overhang_bridge_fan enable_pressure_advance eng_plate_temp
eng_plate_temp_initial_layer fan_cooling_layer_time fan_max_speed fan_min_speed
filament_adhesiveness_category filament_change_length filament_change_length_nc filament_color_name
filament_colour filament_colour_name filament_colour_type filament_cost filament_density
filament_dev_ams_drying_ams_limitations filament_dev_ams_drying_heat_distortion_temperature
filament_dev_ams_drying_temperature filament_dev_ams_drying_time
filament_dev_chamber_drying_bed_temperature filament_dev_chamber_drying_time
filament_dev_drying_cooling_temperature filament_dev_drying_softening_temperature filament_diameter
filament_diameter_map filament_end_gcode filament_extruder_compatibility
filament_idle_travel_cooling_enabled filament_ids filament_is_support filament_map filament_map_2
filament_metal_stickiness filament_minimal_purge_on_wipe_tower filament_multi_colour filament_notes
filament_nozzle_map filament_pre_heating_enabled filament_prime_tower_speed_factor_curve
filament_prime_volume filament_prime_volume_nc filament_printable filament_scarf_gap
filament_scarf_height filament_scarf_length filament_scarf_seam_type filament_settings_id
filament_shrink filament_soluble filament_start_gcode filament_tower_interface_pre_extrusion_dist
filament_tower_interface_pre_extrusion_length filament_tower_interface_print_temp
filament_tower_interface_purge_volume filament_tower_ironing_area filament_type
filament_velocity_adaptation_factor filament_vendor filament_volume_map fins_extrude_safe_temp
first_x_layer_fan_speed first_x_layer_optional_fan_speed first_x_layer_part_fan_speed
full_fan_speed_layer hole_coef_1 hole_coef_2 hole_coef_3 hole_limit_max hole_limit_min
hot_plate_temp hot_plate_temp_initial_layer impact_strength_z inherits ironing_fan_speed
min_temperature_when_ec no_slow_down_for_cooling_on_outwalls nozzle_temperature_range_high
nozzle_temperature_range_low optional_cooling_fan_speed optional_fan_full_speed_layer
overhang_fan_speed overhang_fan_threshold overhang_threshold_participating_cooling
pre_start_fan_time pressure_advance reduce_fan_stop_start_freq slow_down_for_layer_cooling
slow_down_layer_time supertack_plate_temp supertack_plate_temp_initial_layer
temperature_vitrification textured_plate_temp textured_plate_temp_initial_layer
""".split())

MIX_DEFAULTS = {
    "filament_is_mixed": "0", "filament_mixed_components": "",
    "filament_mixed_sublayer_ratios": "", "filament_mixed_gradient": "0",
    "filament_mixed_gradient_range": "", "filament_mixed_gradient_curve": "",
    "filament_mixed_gradient_per_part": "0",
}


def slot_value(cfg, key, index, default=""):
    values = cfg.get(key)
    return values[min(index, len(values)-1)] if isinstance(values, list) and values else default


def expand(cfg, slots):
    """slots contains (donor config, zero-based donor index, original index or None)."""
    size = len(cfg["filament_colour"])
    result = cfg.copy()
    from gradient import chain_slot_ids, read_chains, remap_chain, write_chains
    chains = read_chains(cfg)
    if chains:
        ids = {old+1: i for i, (_, _, old) in enumerate(slots, 1) if old is not None}
        write_chains(result, {ids[owner]: remap_chain(chain, ids) for owner, chain in chains.items()
                              if all(s in ids for s in chain["slots"] + chain_slot_ids(chain))})
    owners = {id(src): [int(v)-1 for v in src.get("filament_self_index", [])] for src, _, _ in slots}
    for key in PER_SLOT | VARIANT | MIX_DEFAULTS.keys():
        if not isinstance(cfg.get(key), list) and key not in MIX_DEFAULTS:
            continue
        values = []
        for src, index, _ in slots:
            data = src.get(key, [])
            default = MIX_DEFAULTS.get(key, slot_value(cfg, key, 0))
            if key in VARIANT and isinstance(data, list) and owners[id(src)] and len(data) == len(owners[id(src)]):
                values.extend(v for v, owner in zip(data, owners[id(src)]) if owner == index)
            else:
                values.append(slot_value(src, key, index, default))
        result[key] = values
    if cfg.get("filament_self_index"):
        result["filament_self_index"] = [str(i+1) for i,(src,idx,_) in enumerate(slots)
                                         for _ in range(max(1, owners[id(src)].count(idx)))]
    for key, before, after in [("inherits_group",1,1), ("different_settings_to_system",1,1),
                                ("compatible_machine_expression_group",1,0), ("compatible_process_expression_group",0,0)]:
        if cfg.get(key):
            original = cfg[key]
            result[key] = original[:before] + [slot_value(src,key,idx+before) if len(src.get(key,[])) ==
                              len(src["filament_colour"])+before+after else "" for src,idx,_ in slots] + (original[-after:] if after else [])
    old_volumes = cfg.get("flush_volumes_vector", [])
    volumes = [v for _,_,old in slots for v in (old_volumes[2*old:2*old+2] if old is not None and
               2*old+1<len(old_volumes) else (old_volumes[:2] if len(old_volumes)>=2 else ["140","140"]))]
    result["flush_volumes_vector"] = volumes
    matrix = cfg.get("flush_volumes_matrix", [])
    result["flush_volumes_matrix"] = [
        matrix[nozzle*size*size + a*size + b] if a is not None and b is not None and (nozzle+1)*size*size <= len(matrix)
        else ("0" if i == j else str(float(volumes[2*i])+float(volumes[2*j+1])))
        for nozzle in range(max(1,len(cfg.get("flush_multiplier",[]))))
        for i,(_,_,a) in enumerate(slots) for j,(_,_,b) in enumerate(slots)]
    return result
