#import "Basic";
#import "File";
Command_Line :: #import "Command_Line";

Arguments :: struct {
    frequency: float64 = 60.0;          @"?Target loop frequency in Hz.";
    method: string = "sleep";           @"?Loop pacing method. Supported: sleep, hybrid, spin.";
    duration_seconds: float64 = 10.0;   @"?How long to run. Must be greater than 0 so the sample buffer can be preallocated.";
    log: bool = false;                  @"?Record this single run and write output_csv after the loop finishes.";
    benchmark: bool = false;            @"?Run all methods across the built-in benchmark frequency set.";
    high_priority_thread: bool = false; @"?Raise this loop thread above normal priority on supported platforms.";
}

LOG_ROOT :: "logs";
BENCHMARK_ROOT :: "benchmarks";

Tick_Sample :: struct {
    tick_index: u64;
    actual_time_seconds: float64;
}

Run_Result :: struct {
    samples: [] Tick_Sample;
    sample_count: int;
    total_seconds: float64;
}

main :: () {
    success, args, is_set, free_args := Command_Line.parse_arguments(Arguments, flags = Command_Line.Default_Argument_Flags | .SHOW_HELP_ON_ERROR);
    if !success return;

    if args.frequency <= 0.0 {
        print("frequency must be greater than zero.\n");
        return;
    }

    if args.duration_seconds <= 0.0 {
        print("duration_seconds must be greater than zero so the sample buffer can be preallocated.\n");
        return;
    }

    if !args.benchmark && !is_supported_method(args.method) {
        print("unknown method '%'. Supported methods: sleep, hybrid, spin\n", args.method);
        return;
    }

    if args.high_priority_thread {
        if set_high_priority_thread() {
            print("raised loop thread priority above normal.\n");
        } else {
            print("could not raise loop thread priority on this platform.\n");
        }
    }

    if args.benchmark {
        run_benchmark(args);
    } else {
        run_single(args);
    }
}

#if OS == .WINDOWS {
    kernel32 :: #system_library "kernel32";

    GetCurrentThread :: () -> *void #foreign kernel32;
    SetThreadPriority :: (hThread: *void, nPriority: s32) -> s32 #foreign kernel32;

    THREAD_PRIORITY_ABOVE_NORMAL :: 1;

    set_high_priority_thread :: () -> bool {
        return SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_ABOVE_NORMAL) != 0;
    }
} else {
    set_high_priority_thread :: () -> bool {
        return false;
    }
}

run_single :: (args: Arguments) {
    if args.log {
        make_directory_if_it_does_not_exist(LOG_ROOT, recursive = true);
        output_csv := single_log_filename(args);
        run_recording(args, output_csv);
    } else {
        run_loop(args);
    }
}

print_run_header :: (args: Arguments, mode: string, output_csv: string = "") {
    print("mwe_periodic_loop %\n", mode);
    print("  method: %\n", args.method);
    print("  high priority thread: %\n", args.high_priority_thread);
    print("  target frequency: % Hz\n", args.frequency);
    print("  target period: % ms\n", (1.0 / args.frequency) * 1000.0);
    print("  duration: % seconds\n", args.duration_seconds);
    if output_csv.count {
        print("  output csv: %\n", output_csv);
    } else {
        print("  output csv: disabled\n");
    }
    print("\n");
}

run_loop :: (args: Arguments) {
    print_run_header(args, "run");

    iterations := run_loop_no_record(args);
    print("completed % iterations.\n", iterations);
}

run_recording :: (args: Arguments, output_csv: string) -> bool {
    print_run_header(args, "recording", output_csv);

    result := run_loop_record(args);
    if write_samples_csv(output_csv, args, result) {
        print("wrote % samples to %\n", result.sample_count, output_csv);
        return true;
    } else {
        print("failed to write samples to %\n", output_csv);
        return false;
    }
}

run_benchmark :: (args: Arguments) {
    make_directory_if_it_does_not_exist(BENCHMARK_ROOT, recursive = true);

    run_dir := benchmark_directory_name(args);
    if !make_directory_if_it_does_not_exist(run_dir, recursive = true) {
        print("failed to create benchmark directory: %\n", run_dir);
        return;
    }

    print("benchmark output directory: %\n", run_dir);
    print("\n");

    run_benchmark_frequency(args, run_dir, 30.0);
    run_benchmark_frequency(args, run_dir, 60.0);
    run_benchmark_frequency(args, run_dir, 120.0);
    run_benchmark_frequency(args, run_dir, 240.0);
    run_benchmark_frequency(args, run_dir, 500.0);
    run_benchmark_frequency(args, run_dir, 1000.0);
}

run_benchmark_frequency :: (base_args: Arguments, run_dir: string, frequency: float64) {
    run_benchmark_case(base_args, run_dir, frequency, "sleep");
    run_benchmark_case(base_args, run_dir, frequency, "hybrid");
    run_benchmark_case(base_args, run_dir, frequency, "spin");
}

run_benchmark_case :: (base_args: Arguments, run_dir: string, frequency: float64, method: string) {
    args := base_args;
    args.frequency = frequency;
    args.method = method;

    output_csv := benchmark_case_filename(run_dir, args);
    run_recording(args, output_csv);
}

benchmark_directory_name :: (args: Arguments) -> string {
    now := to_calendar(current_time_consensus());
    duration_ms := ceil_to_int(args.duration_seconds * 1000.0);
    priority := ifx args.high_priority_thread then "highpri" else "normalpri";

    return tprint("%/%-%-%_%-%-%_duration_%_ms_%",
        BENCHMARK_ROOT,
        formatInt(now.year, minimum_digits = 4),
        formatInt(now.month_starting_at_0 + 1, minimum_digits = 2),
        formatInt(now.day_of_month_starting_at_0 + 1, minimum_digits = 2),
        formatInt(now.hour, minimum_digits = 2),
        formatInt(now.minute, minimum_digits = 2),
        formatInt(now.second, minimum_digits = 2),
        duration_ms,
        priority);
}

single_log_filename :: (args: Arguments) -> string {
    now := to_calendar(current_time_consensus());
    frequency_hz := cast(u64) args.frequency;
    duration_ms := ceil_to_int(args.duration_seconds * 1000.0);
    priority := ifx args.high_priority_thread then "highpri" else "normalpri";

    return tprint("%/%-%-%_%-%-%_%_%_hz_%_ms_%.csv",
        LOG_ROOT,
        formatInt(now.year, minimum_digits = 4),
        formatInt(now.month_starting_at_0 + 1, minimum_digits = 2),
        formatInt(now.day_of_month_starting_at_0 + 1, minimum_digits = 2),
        formatInt(now.hour, minimum_digits = 2),
        formatInt(now.minute, minimum_digits = 2),
        formatInt(now.second, minimum_digits = 2),
        args.method,
        frequency_hz,
        duration_ms,
        priority);
}

benchmark_case_filename :: (run_dir: string, args: Arguments) -> string {
    frequency_hz := cast(u64) args.frequency;
    duration_ms := ceil_to_int(args.duration_seconds * 1000.0);
    priority := ifx args.high_priority_thread then "highpri" else "normalpri";

    return tprint("%/%_%_hz_%_ms_%.csv",
        run_dir,
        args.method,
        frequency_hz,
        duration_ms,
        priority);
}

run_loop_no_record :: (args: Arguments) -> u64 {
    period_seconds := 1.0 / args.frequency;
    iterations := ceil_to_int(args.duration_seconds * args.frequency);

    start_time := current_time_monotonic();

    for sample_index: 0..iterations - 1 {
        tick_index := cast(u64) sample_index + 1;
        target_tick_seconds := cast(float64) tick_index * period_seconds;

        while true {
            now := current_time_monotonic();
            elapsed_seconds := to_float64_seconds(now - start_time);
            remaining_seconds := target_tick_seconds - elapsed_seconds;
            if remaining_seconds <= 0.0 break;

            wait_remaining(remaining_seconds, args.method);
        }
    }

    return cast(u64) iterations;
}

run_loop_record :: (args: Arguments) -> Run_Result {
    period_seconds := 1.0 / args.frequency;
    sample_capacity := ceil_to_int(args.duration_seconds * args.frequency);
    samples := NewArray(sample_capacity, Tick_Sample, initialized = false);

    start_time := current_time_monotonic();
    sample_count := 0;

    while sample_count < samples.count {
        tick_index := cast(u64) sample_count + 1;
        target_tick_seconds := cast(float64) tick_index * period_seconds;

        while true {
            now := current_time_monotonic();
            elapsed_seconds := to_float64_seconds(now - start_time);
            remaining_seconds := target_tick_seconds - elapsed_seconds;
            if remaining_seconds <= 0.0 break;

            wait_remaining(remaining_seconds, args.method);
        }

        tick_time := current_time_monotonic();
        actual_time_seconds := to_float64_seconds(tick_time - start_time);

        samples[sample_count] = .{
            tick_index = tick_index,
            actual_time_seconds = actual_time_seconds,
        };
        sample_count += 1;
    }

    final_time := current_time_monotonic();
    total_seconds := to_float64_seconds(final_time - start_time);
    return .{samples = samples, sample_count = sample_count, total_seconds = total_seconds};
}

ceil_to_int :: (value: float64) -> int {
    result := cast(int) value;
    if cast(float64) result < value result += 1;
    if result < 1 result = 1;
    return result;
}

sleep_remaining :: (remaining_seconds: float64) {
    milliseconds := cast(s32)(remaining_seconds * 1000.0);

    if milliseconds > 0 {
        sleep_milliseconds(milliseconds);
    } else {
        sleep_milliseconds(0);
    }
}

hybrid_wait_remaining :: (remaining_seconds: float64) {
    if remaining_seconds > 0.003 {
        sleep_milliseconds(1);
    } else if remaining_seconds > 0.001 {
        // Yield the rest of this scheduler time slice without requesting a full
        // millisecond sleep. This reduces spin CPU near the deadline while
        // avoiding the larger overshoots that Sleep(1)-style calls can cause.
        sleep_milliseconds(0);
    }
}

wait_remaining :: (remaining_seconds: float64, method: string) {
    if method == "sleep" {
        sleep_remaining(remaining_seconds);
    } else if method == "hybrid" {
        hybrid_wait_remaining(remaining_seconds);
    } else if method == "spin" {
        // Intentional busy wait: the outer loop immediately checks the clock again.
    }
}

is_supported_method :: (method: string) -> bool {
    return method == "sleep" || method == "hybrid" || method == "spin";
}

write_samples_csv :: (path: string, args: Arguments, result: Run_Result) -> bool {
    builder: String_Builder;
    print_to_builder(*builder, "tick_index,actual_time_seconds\n");

    for i: 0..result.sample_count - 1 {
        sample := result.samples[i];
        print_to_builder(*builder, "%,%\n",
            sample.tick_index,
            sample.actual_time_seconds);
    }

    return write_entire_file(path, *builder);
}
