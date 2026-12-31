pub fn desired_speed(profile: u8, thermal: u8, min: f32, max: f32, baseline: f32) -> Option<f32> {
    if !baseline.is_finite() || thermal > 3 || !(min > 0. && min < max && max <= 15000.) {
        return None;
    }
    let fraction = match (profile, thermal) {
        (2, _) | (1, 2..=3) => 1.,
        (1, 1) => 0.75,
        (1, 0) => 0.40,
        _ => return None,
    };
    Some((max * fraction).ceil().max(baseline).clamp(min, max))
}

pub fn needs_change(profile: u8, thermal: u8, min: f32, max: f32, target: f32) -> Option<bool> {
    if !target.is_finite() || target < 0. || target > max + 2. {
        return None;
    }
    Some(desired_speed(profile, thermal, min, max, target)? > target + 2.)
}
#[test]
fn skip_redundant_request() {
    assert_eq!(needs_change(2, 0, 2317., 6550., 6550.), Some(false));
    assert_eq!(needs_change(1, 0, 2317., 6550., 4800.), Some(false));
    assert_eq!(needs_change(1, 2, 2317., 6550., 4800.), Some(true));
    assert_eq!(needs_change(2, 0, 2317., 6550., 2500.), Some(true));
    assert_eq!(needs_change(1, 0, 2317., 6550., f32::NAN), None);
}
