// SDOF responses in a batch (SDOFBatchGPU.swift; `SDOFBatch` in BlastModel): each job one
// component's single degree of freedom under its recorded load, K_LM m x'' + c x' + R(x) = p, stepped
// exactly as `SDOFSystem.integrate` steps it, a thread a job, in float where the CPU is in double.
// Its own library, compiled on its own: it shares nothing with the solver's.
//
// What the CPU's integrator does, step for step: velocity Verlet at the substep the CPU chose (its
// substeps a bin, the steps under load and in all are worked out on the CPU, `SDOFSystem.stepping`,
// so both take the same steps); both half-kicks of a substep take its bin's pressure; the
// resistance on the backbone with permanent set (inward the backbone at the furthest inward
// deflection yet, outward the rebound resistance), or for a brittle system elastic both ways on
// its backbone until it breaks, by its stress reaching its strength or by Brown's integral of
// (sigma / S)^n dt reaching the reference duration; a laminated pane's interlayer then carrying it
// as a membrane until it tears or pulls out; K_LM elastic until it yields, then the mean of elastic
// and plastic up to 2 degrees of support rotation, then plastic. Times come back as the step they
// happened at (-1 for never), and the CPU makes them (n + 1) h in double; Brown's integral comes
// back over the peak stress, and the CPU takes the equivalent stress from the two.
//
// Written so that it also compiles as C++ (Scripts/sdof_batch/, which runs it on the CPU in float
// on Linux against the double reference): plain scalars, `larger` and `smaller` as the Swift's.

#ifndef SDOF_BATCH_HOST
#include <metal_stdlib>
using namespace metal;
#endif

// What a job's flags say.
#define SDOF_BRITTLE 1u           // glass: elastic both ways until it breaks
#define SDOF_MEMBRANE 2u          // a laminated pane's interlayer, once its glass cracks
#define SDOF_RELEASES 4u          // the membrane lets go once it first moves back out
#define SDOF_STRESS_ORDERED 8u    // the stress table's deflections never decrease
#define SDOF_SPAN 16u             // a span, for the load-mass factor's 2 degrees
#define SDOF_WATCH 32u            // a deflection watched for, either way
#define SDOF_EDGE 64u             // the membrane's edge capacity
#define SDOF_FATIGUE 128u         // Brown's integral (else it breaks at its strength)

// One job. Layout mirrored by `SDOFBatchGPU.Job` (Swift).
struct SDOFJob {
    float massPerArea;
    float loadMassElastic;
    float loadMassPlastic;
    float reboundFactor;
    float damping;
    float h;
    float stiffness;
    float smallRotation;        // tan(2 degrees) span / 2: below it, the factors' mean once yielded
    float watch;
    float strength;
    float referenceDuration;
    float fatigueExponent;
    float membraneStiffness;    // shape T / span^2, Pa/m
    float membraneTension;
    float membraneSpan;
    float tearRatio;
    float plateauDeflection;
    float edgeCapacity;
    uint flags;
    uint substeps;
    uint loaded;
    uint total;
    uint firstBin;
    uint firstBackbone;
    uint backboneCount;
    uint firstStress;
    uint stressCount;
    uint pad;
};

// One answer. Layout mirrored by `SDOFBatch.Raw` (Swift).
struct SDOFResult {
    float peakDeflection;
    float reboundDeflection;
    float permanent;
    float lowestAfterPeak;
    float velocityPassing;
    float velocityAtLoss;
    float peakStress;
    float stressAtBreak;
    float deflectionAtBreak;
    float deflectionAtLoss;
    float fatigue;
    float pad;
    int peakStep;
    int reboundStep;
    int passedStep;
    int lostStep;
    int crackedStep;
    int stressAtBreakSet;
    int deflectionAtBreakSet;
    int deflectionAtLossSet;
};

// `Swift.max(x, y)` and `Swift.min(x, y)` as SDOFSystem.integrate's `larger` and `smaller`.
static inline float larger(float x, float y) { return y >= x ? y : x; }
static inline float smaller(float x, float y) { return y < x ? y : x; }

// `SDOFSystem.interpolate`: linear in `table`'s points at `x` past the first, the segment searched
// from `hint` (>= 1), back or on, and `hint` left at it.
static inline float sdofInterpolate(const device float2 *table, uint count, float x, thread uint &hint) {
    uint i = hint;
    while (i > 1u && x <= table[i - 1u].x) i -= 1u;
    while (i < count && !(x <= table[i].x)) i += 1u;
    hint = i;
    if (i >= count) return table[count - 1u].y;
    float2 a = table[i - 1u];
    float2 b = table[i];
    return a.y + (b.y - a.y) * (x - a.x) / (b.x - a.x);
}

// `SDOFSystem.envelope`: the backbone's resistance at `x` >= 0. A backbone's deflections always
// increase (`SDOFSystem.init`), so the hint is kept.
static inline float sdofEnvelope(const device float2 *backbone, uint count, float x, thread uint &hint) {
    if (x <= backbone[0].x) return backbone[0].y / backbone[0].x * x;
    return sdofInterpolate(backbone, count, x, hint);
}

// `SDOFSystem.Brittle.stress`: the largest principal stress at deflection `x` either way.
static inline float sdofStress(const device float2 *stress, uint count, float x, thread uint &hint) {
    x = fabs(x);
    if (!(x > stress[0].x)) return stress[0].y * x / stress[0].x;
    return sdofInterpolate(stress, count, x, hint);
}

static inline SDOFResult sdofIntegrate(SDOFJob s, const device float *bins, const device float2 *tables) {
    SDOFResult out;
    out.peakDeflection = 0.0f;
    out.reboundDeflection = 0.0f;
    out.permanent = 0.0f;
    out.lowestAfterPeak = 0.0f;
    out.velocityPassing = 0.0f;
    out.velocityAtLoss = 0.0f;
    out.peakStress = 0.0f;
    out.stressAtBreak = 0.0f;
    out.deflectionAtBreak = 0.0f;
    out.deflectionAtLoss = 0.0f;
    out.fatigue = 0.0f;
    out.pad = 0.0f;
    out.peakStep = -1;
    out.reboundStep = -1;
    out.passedStep = -1;
    out.lostStep = -1;
    out.crackedStep = -1;
    out.stressAtBreakSet = 0;
    out.deflectionAtBreakSet = 0;
    out.deflectionAtLossSet = 0;

    const device float2 *backbone = tables + s.firstBackbone;
    const device float2 *stress = tables + s.firstStress;
    const device float *load = bins + s.firstBin;
    bool isBrittle = (s.flags & SDOF_BRITTLE) != 0u;
    bool hasMembrane = (s.flags & SDOF_MEMBRANE) != 0u;
    bool stressOrdered = (s.flags & SDOF_STRESS_ORDERED) != 0u;
    bool hasSpan = (s.flags & SDOF_SPAN) != 0u;
    bool hasWatch = (s.flags & SDOF_WATCH) != 0u;
    bool hasFatigue = (s.flags & SDOF_FATIGUE) != 0u;
    float yieldDeflection = backbone[0].x;
    float2 last = backbone[s.backboneCount - 1u];
    float h = s.h;
    float k = s.stiffness;

    float x = 0.0f;
    float v = 0.0f;
    float permanent = 0.0f;
    bool yielded = false;
    bool broken = false;
    bool cracked = false;
    bool lost = false;
    float fatigue = 0.0f;       // Brown's integral over the peak stress, s (below)
    float overStrength = 0.0f;  // (peak stress / strength)^n
    uint inwardHint = 1u;
    uint outwardHint = 1u;
    uint stressHint = 1u;
    float peak = 0.0f;
    float rebound = 0.0f;
    float lowest = 0.0f;
    float r = 0.0f;

    for (uint n = 0u; n < s.total; ++n) {
        float p = n < s.loaded ? load[n / s.substeps] : 0.0f;
        // The first half-kick, on the last step's resistance and deflection.
        {
            float mass = s.loadMassElastic;
            if (yielded) {
                mass = hasSpan && larger(fabs(x), peak) <= s.smallRotation
                    ? 0.5f * (s.loadMassElastic + s.loadMassPlastic) : s.loadMassPlastic;
            }
            v += 0.5f * h * ((p - r - s.damping * v) / (mass * s.massPerArea));
        }
        x += h * v;
        // The resistance at x.
        if (isBrittle) {
            if (broken) {
                r = 0.0f;
            } else if (cracked && hasMembrane) {
                r = s.membraneStiffness * x;
            } else {
                r = x < 0.0f ? -s.reboundFactor * sdofEnvelope(backbone, s.backboneCount, -x, outwardHint)
                             : sdofEnvelope(backbone, s.backboneCount, x, inwardHint);
            }
        } else {
            float elastic = k * (x - permanent);
            float reached = larger(larger(x, peak), yieldDeflection);
            float upper = sdofEnvelope(backbone, s.backboneCount, reached, inwardHint);
            float outward = larger(larger(-x, -rebound), yieldDeflection);
            float lower = -s.reboundFactor * smaller(sdofEnvelope(backbone, s.backboneCount, outward, outwardHint), upper);
            if (elastic > upper) {
                elastic = upper;
                permanent = x - elastic / k;
                yielded = yielded || x > yieldDeflection;
            } else if (elastic < lower) {
                elastic = lower;
                permanent = x - elastic / k;
                yielded = yielded || -x > yieldDeflection;
            }
            r = elastic;
        }
        // The second half-kick, on the new resistance.
        {
            float mass = s.loadMassElastic;
            if (yielded) {
                mass = hasSpan && larger(fabs(x), peak) <= s.smallRotation
                    ? 0.5f * (s.loadMassElastic + s.loadMassPlastic) : s.loadMassPlastic;
            }
            v += 0.5f * h * ((p - r - s.damping * v) / (mass * s.massPerArea));
        }
        int step = int(n);
        if (x > peak) {
            peak = x;
            out.peakStep = step;
            lowest = x;
        } else if (x < lowest) {
            lowest = x;
        }
        if (x < rebound) {
            rebound = x;
            out.reboundStep = step;
        }
        if (hasWatch && out.passedStep < 0 && fabs(x) >= s.watch) {
            out.passedStep = step;
            out.velocityPassing = v;
        }
        if (cracked && !broken && hasMembrane) {
            bool torn = fabs(x) / s.membraneSpan >= s.tearRatio;
            bool released = (s.flags & SDOF_RELEASES) != 0u && v < 0.0f;
            bool pulled = (s.flags & SDOF_EDGE) != 0u
                && s.membraneTension * smaller(fabs(x) / s.plateauDeflection, 1.0f) > s.edgeCapacity;
            if (torn || released || pulled) {
                broken = true;
                lost = true;
                out.lostStep = step;
                out.velocityAtLoss = v;
                out.deflectionAtLoss = fabs(x);
                out.deflectionAtLossSet = 1;
            }
        }
        if (isBrittle && !broken && !cracked) {
            if (!stressOrdered) stressHint = 1u;
            float sigma = sdofStress(stress, s.stressCount, x, stressHint);
            if (hasFatigue) {
                // Brown's integral over the largest stress yet, not the strength: (sigma / S)^n
                // underflows float for a pane whose strength is set out of reach (a pane judged
                // only for its equivalent stress), where (sigma / peak)^n stays near 1. Rescaled
                // when the peak rises; the integral over the strength is this times
                // (peak / S)^n, worked out only when the peak moves.
                if (sigma > out.peakStress) {
                    if (out.peakStress > 0.0f) fatigue *= pow(out.peakStress / sigma, s.fatigueExponent);
                    out.peakStress = sigma;
                    overStrength = pow(sigma / s.strength, s.fatigueExponent);
                }
                if (out.peakStress > 0.0f) fatigue += h * pow(sigma / out.peakStress, s.fatigueExponent);
                broken = fatigue * overStrength >= s.referenceDuration;
            } else {
                out.peakStress = larger(out.peakStress, sigma);
                broken = sigma >= s.strength;
            }
            if (broken && hasMembrane) {
                // Laminated: the glass cracks; the pane holds on its interlayer.
                broken = false;
                cracked = true;
                out.crackedStep = step;
                out.stressAtBreak = sigma;
                out.stressAtBreakSet = 1;
                out.deflectionAtBreak = fabs(x);
                out.deflectionAtBreakSet = 1;
            } else if (broken) {
                lost = true;
                out.lostStep = step;
                out.velocityAtLoss = v;
                out.stressAtBreak = sigma;
                out.stressAtBreakSet = 1;
                out.deflectionAtBreak = fabs(x);
                out.deflectionAtBreakSet = 1;
            }
        }
        if (!cracked && !lost && last.y == 0.0f && fabs(x) >= last.x) {
            lost = true;
            out.lostStep = step;
            out.velocityAtLoss = v;
            if (isBrittle) {
                broken = true;
                out.deflectionAtBreak = fabs(x);
                out.deflectionAtBreakSet = 1;
            }
        }
    }
    out.peakDeflection = peak;
    out.reboundDeflection = rebound;
    out.permanent = permanent;
    out.lowestAfterPeak = lowest;
    out.fatigue = fatigue;
    return out;
}

#ifndef SDOF_BATCH_HOST
// A thread a job; `count` jobs in all. They come longest first (`SDOFBatchGPU.responses`), so that
// a SIMD group's threads take about as many steps as each other.
kernel void sdofBatch(const device SDOFJob *jobs [[buffer(0)]],
                      const device float *bins [[buffer(1)]],
                      const device float2 *tables [[buffer(2)]],
                      device SDOFResult *results [[buffer(3)]],
                      constant uint &count [[buffer(4)]],
                      uint job [[thread_position_in_grid]]) {
    if (job >= count) return;
    results[job] = sdofIntegrate(jobs[job], bins, tables);
}
#endif
