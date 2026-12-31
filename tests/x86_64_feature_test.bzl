load("@bazel_features//:features.bzl", "bazel_features")
load("@rules_testing//lib:analysis_test.bzl", "analysis_test")
load("//cpu/x86_64:x86_64.bzl", "x86_64_level_constraints")

_Selections = provider(fields = ["baseline", "v4", "sse", "avx", "amx_bf16"])

def _selections_impl(ctx):
    return [_Selections(
        baseline = ctx.attr.baseline,
        v4 = ctx.attr.v4,
        sse = ctx.attr.sse,
        avx = ctx.attr.avx,
        amx_bf16 = ctx.attr.amx_bf16,
    )]

_selections = rule(
    implementation = _selections_impl,
    attrs = {
        "baseline": attr.bool(),
        "v4": attr.bool(),
        "sse": attr.string(),
        "avx": attr.string(),
        "amx_bf16": attr.string(),
    },
)

def _runner_selections_impl(ctx):
    return [ctx.attr.selections[_Selections]]

_runner_selections = rule(
    implementation = _runner_selections_impl,
    attrs = {"selections": attr.label(cfg = "exec")},
    toolchains = ["@bazel_tools//tools/cpp:test_runner_toolchain_type"],
)

def _baseline_test(env, target):
    values = target[_Selections]
    env.expect.that_bool(values.baseline).equals(True)
    env.expect.that_bool(values.v4).equals(False)
    env.expect.that_str(values.sse).equals("available")
    env.expect.that_str(values.avx).equals("unavailable")
    env.expect.that_str(values.amx_bf16).equals("unavailable")

def _kernel_test(env, target):
    values = target[_Selections]
    env.expect.that_bool(values.baseline).equals(False)
    env.expect.that_str(values.sse).equals("unavailable")

def _v4_test(env, target):
    values = target[_Selections]
    env.expect.that_bool(values.baseline).equals(True)
    env.expect.that_bool(values.v4).equals(True)
    env.expect.that_str(values.sse).equals("available")
    env.expect.that_str(values.avx).equals("available")

def _arm_test(env, target):
    values = target[_Selections]
    env.expect.that_bool(values.baseline).equals(False)
    env.expect.that_bool(values.v4).equals(False)
    env.expect.that_str(values.sse).equals("unmatched")
    env.expect.that_str(values.avx).equals("unmatched")
    env.expect.that_str(values.amx_bf16).equals("unmatched")

def _feature_state(feature):
    return select({
        "//cpu/x86_64/feature:" + feature: "available",
        "//cpu/x86_64/feature:no_" + feature: "unavailable",
        "//conditions:default": "unmatched",
    })

def x86_64_feature_test_suite(name):
    native.platform(name = name + "_baseline", constraint_values = ["@platforms//cpu:x86_64"])
    native.platform(name = name + "_arm", constraint_values = ["@platforms//cpu:aarch64"])
    native.platform(
        name = name + "_kernel",
        constraint_values = ["@platforms//cpu:x86_64"] + [
            "//cpu/x86_64/feature:" + feature + "_unavailable"
            for feature in ["x87", "mmx", "sse", "sse2"]
        ],
    )
    native.platform(
        name = name + "_v1",
        constraint_values = ["@platforms//cpu:x86_64"] + x86_64_level_constraints("v1"),
    )
    native.platform(
        name = name + "_v4",
        constraint_values = ["@platforms//cpu:x86_64"] + x86_64_level_constraints("v4"),
    )
    _selections(
        name = name + "_selections",
        baseline = select({"//cpu/x86_64:at_least_v1": True, "//conditions:default": False}),
        v4 = select({"//cpu/x86_64:at_least_v4": True, "//conditions:default": False}),
        sse = _feature_state("sse"),
        avx = _feature_state("avx"),
        amx_bf16 = _feature_state("amx-bf16"),
    )
    for platform, impl in [("baseline", _baseline_test), ("kernel", _kernel_test), ("v4", _v4_test), ("arm", _arm_test)]:
        analysis_test(
            name = name + "_" + platform + "_test",
            target = ":" + name + "_selections",
            impl = impl,
            config_settings = {"//command_line_option:platforms": str(Label("//tests:" + name + "_" + platform))},
        )

    # Tests built for v1 can run on v4, but not on a CPU that lacks baseline features.
    if bazel_features.toolchains.has_use_target_platform_constraints:
        _runner_selections(
            name = name + "_runner_selections",
            selections = ":" + name + "_selections",
            tags = ["manual"],
        )
        analysis_test(
            name = name + "_runner_test",
            target = ":" + name + "_runner_selections",
            impl = _v4_test,
            config_settings = {
                "//command_line_option:platforms": str(Label("//tests:" + name + "_v1")),
                "//command_line_option:extra_execution_platforms": [
                    str(Label("//tests:" + name + "_kernel")),
                    str(Label("//tests:" + name + "_v4")),
                ],
            },
        )
