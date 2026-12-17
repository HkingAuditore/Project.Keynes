bool RuntimeEffectPodAuthority::magnitude_scale_self_test(std::string &error) {
    const auto fail = [&error](const char *reason) {
        error = reason;
        return false;
    };
    // One MODIFIER command whose compiled value is 1.0, armed with a 2x scale.
    // Under worker authority the main thread's dispatch_native_modifier is
    // suppressed, so this intent is the ONLY place the multiplier can land: a
    // pod that ignored `magnitude_scale_q16` would emit 1.0 and every synergy
    // would silently be a no-op on the worker.
    RuntimeEffectPodCatalog catalog;
    catalog.metric_key_hashes = {};
    RuntimeEffectPodDefinition definition;
    definition.key_hash = hash_text("scale.fixture");
    definition.cadence_days = 1;
    definition.max_work = 8;
    definition.instruction_begin = 0;
    definition.instruction_count = 2;
    definition.command_begin = 0;
    definition.command_count = 1;
    catalog.definitions.push_back(definition);
    catalog.commands.push_back(RuntimeEffectPodCommandDefinition{
        RuntimeEffectPodAction::MODIFIER_COMMAND, 0, 1,
        RuntimeEffectPodTargetResolver::INSTANCE, 0,
        RuntimeEffectPodValueMode::STACK_TOP, 0, -1, 1,
        hash_text("modifier"), 0, {}});
    RuntimeEffectPodInstruction constant;
    constant.op = RuntimeEffectPodInstructionOp::CONST;
    constant.value = Q16_ONE;
    catalog.instructions.push_back(constant);
    RuntimeEffectPodInstruction emit;
    emit.op = RuntimeEffectPodInstructionOp::EMIT_COMMAND;
    emit.arg0 = 0;
    catalog.instructions.push_back(emit);

    RuntimeEffectPodAuthority authority;
    if (!authority.configure(catalog, error)) return false;
    RuntimeEffectPodInstanceInput input;
    input.instance_id = 11;
    input.generation = 1;
    input.program_id = 0;
    input.source_handle = 5;
    input.target_handle = 6;
    input.target_generation = 1;
    input.magnitude_scale_q16 = Q16_ONE * 2;
    if (!authority.upsert_instance(input, error))
        return fail("effect_scale_instance_rejected");
    RuntimeEffectPodPlan plan;
    if (!authority.plan_day(0, 1, plan, error) || plan.intents.size() != 1u)
        return fail("effect_scale_plan_failed");
    if (plan.intents.front().magnitude_q16 != static_cast<int32_t>(Q16_ONE * 2))
        return fail("effect_scale_not_applied_on_worker");
    // Unscaled control: the same program with the default 1.0 must come out at
    // exactly the compiled value, otherwise "2x" could be an off-by-one clamp.
    RuntimeEffectPodAuthority plain;
    if (!plain.configure(catalog, error)) return false;
    input.instance_id = 12;
    input.magnitude_scale_q16 = Q16_ONE;
    if (!plain.upsert_instance(input, error))
        return fail("effect_scale_control_rejected");
    RuntimeEffectPodPlan plain_plan;
    if (!plain.plan_day(0, 1, plain_plan, error) || plain_plan.intents.size() != 1u)
        return fail("effect_scale_control_plan_failed");
    if (plain_plan.intents.front().magnitude_q16 != static_cast<int32_t>(Q16_ONE))
        return fail("effect_scale_control_changed");

    // Kind 16 derives its scale from the source cap. A cap of 6 yields 1/6,
    // below the generic 0.25x authoring floor, but it is a valid count step.
    definition.key_hash = hash_text("scale.source_count.fixture");
    definition.target_selector_kind = MAX_SELECTOR_KIND;
    definition.min_magnitude_scale_q16 = Q16_ONE / 6;
    catalog.definitions.clear();
    catalog.definitions.push_back(definition);
    RuntimeEffectPodAuthority source_count;
    if (!source_count.configure(catalog, error))
        return fail("effect_source_count_scale_configure_failed");
    input.instance_id = 13;
    input.magnitude_scale_q16 = Q16_ONE / 6;
    if (!source_count.upsert_instance(input, error))
        return fail("effect_source_count_scale_rejected");
    RuntimeEffectPodPlan source_count_plan;
    if (!source_count.plan_day(0, 1, source_count_plan, error) ||
            source_count_plan.intents.size() != 1u)
        return fail("effect_source_count_scale_plan_failed");
    if (source_count_plan.intents.front().magnitude_q16 != Q16_ONE / 6)
        return fail("effect_source_count_scale_clamped");
    return true;
}
