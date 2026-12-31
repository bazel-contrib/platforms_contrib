"""Validates the LLVM detector report and maps features to constraint values."""

load(
    "//cpu/x86_64:x86_64_private.bzl",
    "X86_64_EXTRA_FEATURES",
    "X86_64_FEATURES",
    "X86_64_FEATURE_REFINEMENTS",
    "X86_64_LLVM_FEATURES",
)

visibility(["//private", "//tests"])

# Fixed x86-64 capabilities without useful driver-level disable controls.
_X86_64_FIXED_FEATURES = ["64bit", "cmov", "cx8"]
_X86_64_REPORTED_FEATURES = X86_64_LLVM_FEATURES + _X86_64_FIXED_FEATURES

def _feature_map_error(features, expected, kind):
    if type(features) != "dict":
        return "The CPU feature detector's {} must be a dictionary".format(kind)
    missing = sorted([name for name in expected if name not in features])
    unknown = sorted([name for name in features if name not in expected])
    if missing or unknown:
        return "CPU detector {} mismatch: missing [{}], unknown [{}]".format(
            kind,
            ", ".join(missing),
            ", ".join(unknown),
        )
    for name, value in features.items():
        if type(value) != "bool":
            return "CPU detector feature {} must be a boolean".format(name)
    return None

def _report_error(report):
    if type(report) != "dict":
        return "The CPU feature detector must report a JSON object"
    if type(report.get("cpu")) != "string" or not report["cpu"]:
        return "The CPU feature detector must report a nonempty cpu"
    for field, expected in [("features", _X86_64_REPORTED_FEATURES), ("extras", X86_64_EXTRA_FEATURES)]:
        error = _feature_map_error(report.get(field), expected, field)
        if error:
            return error
    for name, parent in X86_64_FEATURE_REFINEMENTS.items():
        if report["features"][name] and not report["features"][parent]:
            return "CPU detector feature {} requires {}".format(name, parent)
    return None

def x86_64_feature_constraint_names(report):
    """Maps a complete x86-64 detector report to constraints for //host:native.

    Args:
        report: The decoded JSON object from the CPU feature detector.

    Returns:
        Sorted constraint names for detected features and missing baseline features.
    """
    error = _report_error(report)
    if error:
        fail(error)
    features = report["features"] | report["extras"]

    # //host:native inherits no CPU features. Let missing features default to unavailable
    # so runners using use_target_platform_constraints can run on CPUs that have them.
    # Baseline features default to available, so their absence must be explicit.
    return sorted([
        name + ("_available" if features[name] else "_unavailable")
        for name in X86_64_LLVM_FEATURES + X86_64_EXTRA_FEATURES
        if features[name] or name in X86_64_FEATURES["v1"]
    ])

validation_for_tests = struct(report_error = _report_error)
