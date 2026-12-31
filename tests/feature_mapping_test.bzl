"""Tests for x86-64 host feature detection and runner selection."""

load("@bazel_features//:features.bzl", "bazel_features")
load("@rules_testing//lib:analysis_test.bzl", "analysis_test")
load("@rules_testing//lib:test_suite.bzl", "test_suite")
load("//cpu/x86_64:x86_64_private.bzl", "X86_64_EXTRA_FEATURES", "X86_64_FEATURES", "X86_64_LLVM_FEATURES")
load("//private:feature_mapping.bzl", "validation_for_tests", "x86_64_feature_constraint_names")

visibility("private")

def _report():
    return {
        "cpu": "generic",
        "features": {name: False for name in X86_64_LLVM_FEATURES + ["cmov", "64bit", "cx8"]},
        "extras": {name: False for name in X86_64_EXTRA_FEATURES},
    }

def _feature_constraints_test(env):
    report = _report()
    report["features"]["x87"] = True
    report["features"]["avx512f"] = True
    report["features"]["avx512bf16"] = True
    report["extras"]["rdtscp"] = True
    env.expect.that_collection(x86_64_feature_constraint_names(report)).contains_exactly([
        "avx512bf16_available",
        "avx512f_available",
        "fxsr_unavailable",
        "mmx_unavailable",
        "rdtscp_available",
        "sse2_unavailable",
        "sse_unavailable",
        "x87_available",
    ])

def _missing_feature_test(env):
    report = _report()
    report["features"].pop("crc32")
    env.expect.that_str(validation_for_tests.report_error(report)).contains("missing [crc32]")

def _unknown_feature_test(env):
    report = _report()
    report["features"]["sse4_2"] = True
    env.expect.that_str(validation_for_tests.report_error(report)).contains("unknown [sse4_2]")

def _malformed_report_test(env):
    for report in [None, []]:
        env.expect.that_str(validation_for_tests.report_error(report)).contains("JSON object")
    report = _report()
    report["features"]["avx"] = 1
    env.expect.that_str(validation_for_tests.report_error(report)).contains("must be a boolean")
    report = _report()
    report["extras"] = []
    env.expect.that_str(validation_for_tests.report_error(report)).contains("must be a dictionary")
    report = _report()
    report["cpu"] = ""
    env.expect.that_str(validation_for_tests.report_error(report)).contains("nonempty cpu")

def _missing_prerequisite_test(env):
    report = _report()
    report["features"]["avx10.2"] = True
    env.expect.that_str(validation_for_tests.report_error(report)).contains("requires avx10.1")

_Avx2Info = provider("Whether select() considers AVX2 available.", fields = ["available"])

def _avx2_impl(ctx):
    return [_Avx2Info(available = ctx.attr.available)]

_avx2 = rule(implementation = _avx2_impl, attrs = {"available": attr.bool()})

def _runner_avx2_impl(ctx):
    return [ctx.attr.avx2[_Avx2Info]]

_runner_avx2 = rule(
    implementation = _runner_avx2_impl,
    attrs = {"avx2": attr.label(cfg = "exec")},
    toolchains = ["@bazel_tools//tools/cpp:test_runner_toolchain_type"],
)

def _expect_avx2(available):
    def impl(env, target):
        env.expect.that_bool(target[_Avx2Info].available).equals(available)

    return impl

def _runner_tests(name):
    report = _report()
    report["features"].update([(feature, True) for feature in X86_64_FEATURES["v1"]])
    for platform, features in {
        "detected": x86_64_feature_constraint_names(report),
        "explicit_negative": ["avx2_unavailable"],
        "avx2_worker": ["avx2_available"],
    }.items():
        native.platform(
            name = name + "_" + platform,
            constraint_values = ["@platforms//cpu:x86_64"] + ["//cpu/x86_64/feature:" + feature for feature in features],
        )
    _avx2(
        name = name + "_select",
        available = select({
            "//cpu/x86_64/feature:avx2": True,
            "//cpu/x86_64/feature:no_avx2": False,
        }),
        tags = ["manual"],
    )
    _runner_avx2(
        name = name + "_run",
        avx2 = ":" + name + "_select",
        tags = ["manual"],
    )
    for target, platform, available in [
        ("select", "detected", False),
        ("select", "explicit_negative", False),
        ("run", "detected", True),
        ("run", "explicit_negative", False),
    ]:
        analysis_test(
            name = "{}_{}_{}_test".format(name, target, platform),
            target = ":" + name + "_" + target,
            impl = _expect_avx2(available),
            config_settings = {
                "//command_line_option:platforms": str(Label(":" + name + "_" + platform)),
                # Bazel picks the first compatible platform.
                "//command_line_option:extra_execution_platforms": [
                    str(Label(":" + name + "_avx2_worker")),
                    str(Label(":" + name + "_explicit_negative")),
                ],
            },
        )

def feature_mapping_test_suite(name):
    test_suite(
        name = name,
        basic_tests = [
            _feature_constraints_test,
            _missing_feature_test,
            _unknown_feature_test,
            _malformed_report_test,
            _missing_prerequisite_test,
        ],
    )
    if bazel_features.toolchains.has_use_target_platform_constraints:
        _runner_tests(name + "_runner")
