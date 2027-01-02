load("//private:compat_constraint_setting.bzl", "compat_constraint_setting")

visibility(["//cpu/x86_64/..."])

def _feature_state_impl(ctx):
    available = ctx.target_platform_has_constraint(ctx.attr.available[platform_common.ConstraintValueInfo])
    return [config_common.FeatureFlagInfo(value = "available" if available else "unavailable")]

_feature_state = rule(
    implementation = _feature_state_impl,
    attrs = {"available": attr.label(providers = [platform_common.ConstraintValueInfo])},
)

def x86_64_feature(name, baseline = False, refines = None):
    """Defines feature constraints and the config settings to select() on them.

    Args:
        name: Name of the CPU feature.
        baseline: Whether the feature is available unless a platform states otherwise.
        refines: Prerequisite feature; defaults to the x86-64 CPU constraint.
    """
    setting = name + "_setting"
    available = name + "_available"
    values = [available]
    default = {}

    # A platform that omits a feature outside the baseline doesn't promise that it's unavailable:
    # tests built for the platform can also run on CPUs that have the feature.
    if baseline:
        values.append(name + "_unavailable")
        default["default_constraint_value"] = available
    compat_constraint_setting(
        name = setting,
        refines_constraint_value = ":{}_available".format(refines) if refines else "@platforms//cpu:x86_64",
        **default
    )
    for value in values:
        native.constraint_value(
            name = value,
            constraint_setting = ":" + setting,
            visibility = ["//visibility:public"],
        )

    state = name + "_state"
    _feature_state(name = state, available = ":" + available)
    native.config_setting(
        name = name,
        constraint_values = ["@platforms//cpu:x86_64", ":" + available],
        visibility = ["//visibility:public"],
    )
    native.config_setting(
        name = "no_" + name,
        constraint_values = ["@platforms//cpu:x86_64"],
        flag_values = {":" + state: "unavailable"},
        visibility = ["//visibility:public"],
    )
