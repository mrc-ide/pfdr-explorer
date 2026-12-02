import { describe, expect, it } from 'vitest';
import { toRegionStatistics } from './prevalences.ts';

const DECIMAL_PLACES = 6;

describe('toRegionStatistics', () => {
  it('turns columns into one entry per region, keeping prevalence in percent', () => {
    const regions = toRegionStatistics(
      { admin1: ['MLI.1_1', 'MLI.2_1'], median: [29.31, null], SD: [1.86, 5] },
      'admin1',
    );
    expect(regions).toHaveLength(2);
    expect(regions[0].id).toBe('MLI.1_1');
    expect(regions[0].percent.median).toBe(29.31);
    expect(regions[0].percent.SD).toBe(1.86);
    expect(regions[1].percent.median).toBeNull();
  });

  it('turns exceedance probabilities into percent', () => {
    const regions = toRegionStatistics(
      { admin1: ['MLI.1_1', 'MLI.2_1'], exceedance_5: [0.954, null] },
      'admin1',
    );
    expect(regions[0].percent.exceedance_5).toBeCloseTo(95.4, DECIMAL_PLACES);
    expect(regions[1].percent.exceedance_5).toBeNull();
  });

  it('ignores columns that are not model statistics', () => {
    const [region] = toRegionStatistics({ admin0: ['MLI'], date: ['2024-05'], median: [50] }, 'admin0');
    expect(region.percent).toEqual({ median: 50 });
  });

  it('refuses a row without a region code', () => {
    expect(() => toRegionStatistics({ admin1: [null], median: [0.5] }, 'admin1'))
      .toThrow('Row 1: "admin1" should be a region code, but is null.');
  });

  it('refuses a statistic that is not a number', () => {
    expect(() => toRegionStatistics({ admin1: ['A', 'B'], median: [0.5, '0.4'] }, 'admin1'))
      .toThrow('Row 2: "median" should be a number or empty, but is "0.4".');
  });
});
