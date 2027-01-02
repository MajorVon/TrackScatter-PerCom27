/*
 * packet_detect_first_mex
 *
 * Fixed CBW20 / 20 MHz implementation of the L-STF packet detection
 * statistic used by wlan.internal.detectPackets.  It returns the first
 * detected packet offset relative to the supplied waveform and offset, or
 * -1 when no packet is detected.
 */

#include "mex.h"
#include "matrix.h"
#include <math.h>

#define SYMBOL_LEN 16
#define LSTF_LEN 160
#define HALF_LSTF_LEN 80
#define CORR_LEN 129
#define HIT_COUNT 24
#define RELATIVE_LIMIT 48

typedef struct {
    double re;
    double im;
} ComplexValue;

static ComplexValue read_complex(const mxArray *a, mwIndex index)
{
    const mxComplexDouble *data;
    ComplexValue r;
    data = mxGetComplexDoubles(a);
    r.re = data[index].real;
    r.im = data[index].imag;
    return r;
}

static double abs_squared(ComplexValue x)
{
    return x.re * x.re + x.im * x.im;
}

static ComplexValue conjugate_product(ComplexValue delayed, ComplexValue actual)
{
    ComplexValue r;
    r.re = delayed.re * actual.re + delayed.im * actual.im;
    r.im = delayed.re * actual.im - delayed.im * actual.re;
    return r;
}

static ComplexValue sample_or_zero(const mxArray *x, mwIndex index, mwSize n)
{
    ComplexValue z;
    if (index >= n) {
        z.re = 0.0;
        z.im = 0.0;
        return z;
    }
    return read_complex(x, index);
}

void mexFunction(int nlhs, mxArray *plhs[], int nrhs, const mxArray *prhs[])
{
    const mxArray *waveform;
    ComplexValue actual;
    ComplexValue delayed;
    ComplexValue corr;
    double threshold;
    double offsetValue;
    double pNoise;
    double cRe;
    double cIm;
    double p;
    double metric;
    mwSize n;
    mwSize offset;
    mwSize inputLength;
    mwSize padding;
    mwSize numBlocks;
    mwSize block;
    mwSize start;
    mwSize paddedLength;
    mwSize numStarts;
    mwSize relative;
    mwSize k;
    mwSize j;
    double *metrics;
    int hits[CORR_LEN];
    int hitCount;
    int firstHit;
    int valid;
    int t;
    int result;

    if (nrhs != 3 || nlhs > 1) {
        mexErrMsgIdAndTxt("RCTB:detect:Usage",
                          "Usage: offset = packet_detect_first_mex(waveform,searchOffset,threshold)");
    }
    waveform = prhs[0];
    if (!mxIsDouble(waveform) || !mxIsComplex(waveform) ||
        mxGetNumberOfElements(waveform) == 0) {
        mexErrMsgIdAndTxt("RCTB:detect:InvalidWaveform",
                          "waveform must be a non-empty complex double array.");
    }
    if (mxGetNumberOfElements(prhs[1]) != 1 || mxIsComplex(prhs[1]) ||
        (!mxIsDouble(prhs[1]) && !mxIsSingle(prhs[1]))) {
        mexErrMsgIdAndTxt("RCTB:detect:InvalidOffset",
                          "searchOffset must be a real numeric scalar.");
    }
    if (mxGetNumberOfElements(prhs[2]) != 1 || mxIsComplex(prhs[2]) ||
        (!mxIsDouble(prhs[2]) && !mxIsSingle(prhs[2]))) {
        mexErrMsgIdAndTxt("RCTB:detect:InvalidThreshold",
                          "threshold must be a real numeric scalar.");
    }

    offsetValue = mxGetScalar(prhs[1]);
    threshold = mxGetScalar(prhs[2]);
    if (offsetValue < 0.0 || offsetValue != floor(offsetValue)) {
        mexErrMsgIdAndTxt("RCTB:detect:InvalidOffset",
                          "searchOffset must be a nonnegative integer.");
    }
    if (threshold <= 0.0 || threshold > 1.0 || !mxIsFinite(threshold)) {
        mexErrMsgIdAndTxt("RCTB:detect:InvalidThreshold",
                          "threshold must be in (0,1].");
    }

    n = mxGetNumberOfElements(waveform);
    offset = (mwSize)offsetValue;
    result = -1;
    if (offset < n) {
        inputLength = n - offset;
        if (inputLength <= HALF_LSTF_LEN) {
            padding = LSTF_LEN - inputLength;
        } else {
            padding = HALF_LSTF_LEN *
                (mwSize)ceil((double)inputLength / (double)HALF_LSTF_LEN) - inputLength;
        }
        numBlocks = (inputLength + padding) / HALF_LSTF_LEN;
        pNoise = mxGetEps();
        paddedLength = numBlocks * HALF_LSTF_LEN;
        numStarts = paddedLength - 2 * SYMBOL_LEN + 1;
        metrics = (double *)mxMalloc(numStarts * sizeof(double));

        /* Compute the decision statistic with a rolling 16-sample window.
         * This is algebraically the same as filter(ones(16),...) in
         * wlan.internal.detectPackets, without recomputing 16 products for
         * every candidate location. */
        cRe = 0.0;
        cIm = 0.0;
        p = 0.0;
        for (k = 0; k < SYMBOL_LEN; ++k) {
            actual = sample_or_zero(waveform, offset + k, n);
            delayed = sample_or_zero(waveform, offset + k + SYMBOL_LEN, n);
            corr = conjugate_product(delayed, actual);
            cRe += corr.re;
            cIm += corr.im;
            p += (abs_squared(delayed) + abs_squared(actual)) / 2.0;
        }
        for (relative = 0; relative < numStarts && result < 0; ++relative) {
            if (relative > 0) {
                actual = sample_or_zero(waveform, offset + relative - 1, n);
                delayed = sample_or_zero(waveform, offset + relative - 1 + SYMBOL_LEN, n);
                corr = conjugate_product(delayed, actual);
                cRe -= corr.re;
                cIm -= corr.im;
                p -= (abs_squared(delayed) + abs_squared(actual)) / 2.0;

                actual = sample_or_zero(waveform, offset + relative - 1 + SYMBOL_LEN, n);
                delayed = sample_or_zero(waveform, offset + relative - 1 + 2 * SYMBOL_LEN, n);
                corr = conjugate_product(delayed, actual);
                cRe += corr.re;
                cIm += corr.im;
                p += (abs_squared(delayed) + abs_squared(actual)) / 2.0;
            }
            cRe /= (double)SYMBOL_LEN;
            cIm /= (double)SYMBOL_LEN;
            p = p / (double)SYMBOL_LEN + pNoise;
            metric = (cRe * cRe + cIm * cIm) / (p * p);
            metrics[relative] = metric;
            cRe *= (double)SYMBOL_LEN;
            cIm *= (double)SYMBOL_LEN;
            p = (p - pNoise) * (double)SYMBOL_LEN;

            /* A block is eligible as soon as its 129 statistics are
             * available.  This preserves wlanPacketDetect's early return. */
            if (relative >= CORR_LEN - 1 &&
                    ((relative - (CORR_LEN - 1)) % HALF_LSTF_LEN) == 0) {
                block = (relative - (CORR_LEN - 1)) / HALF_LSTF_LEN;
                start = block * HALF_LSTF_LEN;
                hitCount = 0;
                firstHit = -1;
                for (j = 0; j < CORR_LEN; ++j) {
                    hits[j] = metrics[start + j] > threshold;
                    if (hits[j]) {
                        ++hitCount;
                        if (firstHit < 0) {
                            firstHit = (int)j;
                        }
                    }
                }

                if (hitCount >= HIT_COUNT && firstHit >= 0) {
                    valid = 1;
                    t = 0;
                    for (j = (mwSize)firstHit + 1; j < CORR_LEN && t < SYMBOL_LEN - 1; ++j) {
                        if (hits[j]) {
                            if ((int)j - firstHit > RELATIVE_LIMIT) {
                                valid = 0;
                                break;
                            }
                            ++t;
                        }
                    }
                    if (valid) {
                        result = (int)(firstHit + block * HALF_LSTF_LEN);
                    }
                }
            }
        }
        mxFree(metrics);
    }

    plhs[0] = mxCreateDoubleScalar((double)result);
}
