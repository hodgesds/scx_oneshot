---
name: scientific-method
description: Guide rigorous empirical testing and hypothesis validation when Claude encounters unknown problems. Use when empirical testing is needed, creating or testing hypotheses, analyzing experimental data, running statistical tests, or when the user mentions experiments, hypothesis testing, empirical validation, statistical analysis, A/B testing, performance comparison, or scientific method.
---

# Scientific Method Skill

Apply rigorous scientific methodology to test hypotheses, analyze data, and draw evidence-based conclusions when encountering unknown problems or questions that require empirical validation.

## What This Skill Does

When applying the scientific method, I will:

1. **Formulate testable hypotheses** - Structure clear null and alternative hypotheses
2. **Design controlled experiments** - Plan data collection with proper controls and variables
3. **Validate data quality** - Check completeness, distribution, outliers, and sample size
4. **Select appropriate statistical tests** - Choose tests based on data characteristics
5. **Execute rigorous analysis** - Run statistical tests with proper methodology
6. **Calculate effect sizes** - Report practical significance alongside statistical significance
7. **Interpret results objectively** - Draw conclusions based on evidence, not assumptions
8. **Document experiments** - Store complete records for reproducibility
9. **Generate visualizations** - Create plots to communicate findings clearly
10. **Ensure reproducibility** - Record all parameters, code, and data

## When to Use This Skill

This skill is invoked when:

- **Unknown problems** need empirical validation
- **Performance comparisons** require statistical evidence (e.g., "Is version A faster than B?")
- **Bug investigation** needs data-driven hypothesis testing
- **System behavior** requires analysis (e.g., "Does load affect latency?")
- **A/B testing** needs proper statistical validation
- **Optimization validation** requires proof of improvement
- **Root cause analysis** benefits from systematic testing
- **User mentions keywords**: experiment, hypothesis, empirical validation, statistical analysis, significance test, A/B test, performance test

## Key Principles

1. **Scientific Rigor** - Follow established statistical methodology
2. **Pre-registration** - State hypotheses and significance threshold BEFORE seeing data
3. **Data Quality First** - Ensure data meets requirements for chosen tests
4. **Appropriate Methods** - Use correct statistical tests for data type and hypothesis
5. **Transparent Reporting** - Report all results, including effect sizes and confidence intervals
6. **Reproducibility** - Document everything needed to recreate analysis
7. **Practical Significance** - Consider real-world impact, not just p-values
8. **Avoid P-hacking** - Never modify hypotheses after seeing data

## Scientific Method Workflow

### Step 1: Problem Identification

Clearly define the question or uncertainty:
- What do we want to know?
- What decision depends on this?
- What would different answers mean?

### Step 2: Hypothesis Formation

Create testable hypotheses:

**Null Hypothesis (H₀)**: The baseline assumption (usually "no effect" or "no difference")
**Alternative Hypothesis (H₁)**: What we're testing for (directional or non-directional)

Examples:
- H₀: μ₁ = μ₂ (means are equal)
- H₁: μ₁ ≠ μ₂ (two-tailed: means differ)
- H₁: μ₁ < μ₂ (one-tailed: μ₁ is less than μ₂)

### Step 3: Experimental Design

Design the experiment:
- **Independent variable(s)**: What we manipulate or compare
- **Dependent variable(s)**: What we measure
- **Control variables**: What we keep constant
- **Sample size**: How many observations needed
- **Randomization**: How to avoid bias

### Step 4: Data Requirements

**CRITICAL**: Ask user for significance threshold (α) before data collection:

```
"What significance threshold (α) would you like to use for this hypothesis test?
- α = 0.05 (standard) - 5% chance of false positive, commonly used
- α = 0.01 (strict) - 1% chance of false positive, more conservative
- α = 0.10 (exploratory) - 10% chance of false positive, for preliminary investigation"
```

Also determine:
- Required sample size for desired power
- Data format and collection method
- Storage location (local or global)

### Step 5: Data Quality Validation

Before analysis, validate:

**Completeness**:
- Check for missing values
- Verify sample size meets requirements
- Confirm all variables collected

**Consistency**:
- Check data types match expectations
- Verify value ranges are reasonable
- Look for data entry errors

**Distribution**:
- Test normality if needed for parametric tests
- Check for skewness and outliers
- Verify equal variance if required

**Independence**:
- Check for autocorrelation (time series)
- Verify random sampling assumptions

### Step 6: Statistical Test Selection

Choose test based on:

**Data Type**:
- Continuous → t-test, ANOVA, regression
- Categorical → chi-square, Fisher's exact
- Ordinal → non-parametric tests

**Number of Groups**:
- 2 groups → t-test or Mann-Whitney U
- 3+ groups → ANOVA or Kruskal-Wallis

**Distribution**:
- Normal + equal variance → parametric tests
- Non-normal or unequal variance → non-parametric tests

**Relationship Type**:
- Comparison → t-test, ANOVA
- Association → correlation, chi-square
- Prediction → regression

### Step 7: Analysis Execution

Run the analysis:
1. Load and prepare data
2. Calculate descriptive statistics
3. Execute statistical test
4. Calculate p-value and test statistic
5. Compute confidence intervals
6. Calculate effect size
7. Generate visualizations

### Step 8: Result Interpretation

Interpret findings:

**Statistical Significance**:
- If p-value < α: Reject null hypothesis
- If p-value ≥ α: Fail to reject null hypothesis

**Effect Size**:
- Small, medium, or large practical impact?
- Is the effect meaningful in context?

**Confidence Intervals**:
- What's the range of plausible values?
- Does the interval exclude the null value?

**Practical Significance**:
- Is the statistically significant effect large enough to matter?

### Step 9: Documentation

Store experiment in structured format:
- Create unique experiment ID
- Save metadata (hypothesis, parameters, α)
- Store raw and processed data
- Save analysis code/commands
- Generate results report
- Create visualizations
- Archive everything for reproducibility

## Data Requirements and Quality Checks

### Supported Data Formats

**CSV/TSV Files**:
```python
import pandas as pd
df = pd.read_csv('data.csv')
# or
df = pd.read_csv('data.tsv', sep='\t')
```

**JSON/JSONL**:
```python
# JSON
df = pd.read_json('data.json')

# JSONL (line-delimited)
df = pd.read_json('data.jsonl', lines=True)
```

**Direct Command Output**:
```bash
# Example: Benchmark timing data
for i in {1..100}; do
  /usr/bin/time -f "%e" ./command 2>&1 | tail -1
done > timing_data.txt
```

**Time-Series Data**:
```python
df = pd.read_csv('metrics.csv', parse_dates=['timestamp'])
df = df.set_index('timestamp')
```

### Quality Check Procedures

**Check for Missing Values**:
```python
# Count missing values per column
missing = df.isnull().sum()
print(f"Missing values:\n{missing}")

# Calculate percentage
missing_pct = (df.isnull().sum() / len(df)) * 100
print(f"Missing percentage:\n{missing_pct}")
```

**Verify Sample Size**:
```python
# Basic rule of thumb
n = len(df)
print(f"Sample size: {n}")

# For t-test: n >= 30 preferred (CLT)
# For chi-square: expected frequency >= 5 per cell
# Power analysis for precise requirements
```

**Check Distribution (Normality)**:
```python
from scipy import stats

# Shapiro-Wilk test (for n < 5000)
stat, p = stats.shapiro(df['value'])
print(f"Shapiro-Wilk: W={stat:.4f}, p={p:.4f}")
if p > 0.05:
    print("Data appears normally distributed")

# Kolmogorov-Smirnov test (for n >= 5000)
stat, p = stats.kstest(df['value'], 'norm')
print(f"K-S test: D={stat:.4f}, p={p:.4f}")
```

**Detect Outliers**:
```python
import numpy as np

# IQR method
Q1 = df['value'].quantile(0.25)
Q3 = df['value'].quantile(0.75)
IQR = Q3 - Q1
outliers = ((df['value'] < Q1 - 1.5*IQR) | (df['value'] > Q3 + 1.5*IQR))
print(f"Outliers detected: {outliers.sum()}")

# Z-score method (for normal distributions)
z_scores = np.abs(stats.zscore(df['value']))
outliers_z = z_scores > 3
print(f"Outliers (|z| > 3): {outliers_z.sum()}")
```

**Check Equal Variance**:
```python
# Levene's test for equal variance
group1 = df[df['group'] == 'A']['value']
group2 = df[df['group'] == 'B']['value']
stat, p = stats.levene(group1, group2)
print(f"Levene's test: F={stat:.4f}, p={p:.4f}")
if p > 0.05:
    print("Equal variance assumption met")
```

## Statistical Methods

### Parametric Tests (Assume Normal Distribution)

**One-Sample T-Test**:
Test if sample mean differs from known value
```python
from scipy import stats
t_stat, p_value = stats.ttest_1samp(data, popmean=expected_value)
```

**Independent Samples T-Test**:
Compare means of two independent groups
```python
t_stat, p_value = stats.ttest_ind(group1, group2, equal_var=True)
# Use equal_var=False for Welch's t-test (unequal variances)
```

**Paired Samples T-Test**:
Compare means of paired/matched observations
```python
t_stat, p_value = stats.ttest_rel(before, after)
```

**One-Way ANOVA**:
Compare means of 3+ independent groups
```python
f_stat, p_value = stats.f_oneway(group1, group2, group3)
```

**Two-Way ANOVA**:
Analyze effect of two factors
```python
import statsmodels.api as sm
from statsmodels.formula.api import ols

model = ols('value ~ C(factor1) + C(factor2) + C(factor1):C(factor2)', data=df).fit()
anova_table = sm.stats.anova_lm(model, typ=2)
```

**Linear Regression**:
Model relationship between continuous variables
```python
from scipy import stats
slope, intercept, r_value, p_value, std_err = stats.linregress(x, y)
```

**Multiple Regression**:
Model with multiple predictors
```python
import statsmodels.api as sm

X = df[['predictor1', 'predictor2', 'predictor3']]
y = df['outcome']
X = sm.add_constant(X)  # Add intercept
model = sm.OLS(y, X).fit()
print(model.summary())
```

### Non-Parametric Tests (Distribution-Free)

**Mann-Whitney U Test**:
Compare two independent groups (non-parametric alternative to t-test)
```python
u_stat, p_value = stats.mannwhitneyu(group1, group2, alternative='two-sided')
```

**Wilcoxon Signed-Rank Test**:
Compare paired samples (non-parametric alternative to paired t-test)
```python
w_stat, p_value = stats.wilcoxon(before, after)
```

**Kruskal-Wallis H Test**:
Compare 3+ independent groups (non-parametric alternative to one-way ANOVA)
```python
h_stat, p_value = stats.kruskal(group1, group2, group3)
```

**Friedman Test**:
Compare 3+ related groups (non-parametric repeated measures)
```python
from scipy.stats import friedmanchisquare
chi_stat, p_value = friedmanchisquare(group1, group2, group3)
```

**Spearman Correlation**:
Measure monotonic relationship (non-parametric)
```python
rho, p_value = stats.spearmanr(x, y)
```

### Categorical Data Tests

**Chi-Square Test**:
Test independence of categorical variables
```python
from scipy.stats import chi2_contingency

# Create contingency table
contingency_table = pd.crosstab(df['variable1'], df['variable2'])

# Run test
chi2, p_value, dof, expected = chi2_contingency(contingency_table)
```

**Fisher's Exact Test**:
Test independence for 2x2 tables with small samples
```python
from scipy.stats import fisher_exact

# 2x2 contingency table
table = [[a, b], [c, d]]
odds_ratio, p_value = fisher_exact(table)
```

### Advanced Tests and Diagnostics

**Shapiro-Wilk Normality Test**:
```python
stat, p = stats.shapiro(data)
```

**Kolmogorov-Smirnov Test**:
```python
stat, p = stats.kstest(data, 'norm')
```

**Levene's Test (Equal Variance)**:
```python
stat, p = stats.levene(group1, group2, group3)
```

**Bartlett's Test (Equal Variance, assumes normality)**:
```python
stat, p = stats.bartlett(group1, group2, group3)
```

**Post-Hoc Tests** (after significant ANOVA):
```python
from statsmodels.stats.multicomp import pairwise_tukeyhsd

# Tukey HSD test
tukey = pairwise_tukeyhsd(df['value'], df['group'], alpha=0.05)
print(tukey)
```

**Effect Size Calculations**:
```python
import numpy as np

# Cohen's d (for t-tests)
def cohens_d(group1, group2):
    n1, n2 = len(group1), len(group2)
    var1, var2 = group1.var(), group2.var()
    pooled_std = np.sqrt(((n1-1)*var1 + (n2-1)*var2) / (n1+n2-2))
    return (group1.mean() - group2.mean()) / pooled_std

# Eta-squared (for ANOVA)
def eta_squared(f_stat, df_between, df_within):
    return (f_stat * df_between) / (f_stat * df_between + df_within)

# R-squared (from regression output)
# Available in model.rsquared for statsmodels
```

**Power Analysis**:
```python
from statsmodels.stats.power import ttest_power

# Calculate required sample size
power = ttest_power(effect_size=0.5, nobs=50, alpha=0.05)
print(f"Statistical power: {power:.3f}")
```

## Tools and Libraries

### Python Statistical Stack

**Core Libraries**:
```python
import pandas as pd              # Data manipulation
import numpy as np               # Numerical operations
import scipy.stats as stats      # Statistical tests
import matplotlib.pyplot as plt  # Basic plotting
import seaborn as sns            # Statistical visualization
```

**Advanced Statistics**:
```python
import statsmodels.api as sm                 # Regression, ANOVA, time series
from statsmodels.formula.api import ols     # Formula-based models
from statsmodels.stats.power import *       # Power analysis
from statsmodels.stats.multicomp import *   # Multiple comparisons
```

**Installation** (for reference, not auto-installed):
```bash
pip install pandas numpy scipy matplotlib seaborn statsmodels
```

### Data Loading Examples

**CSV with headers**:
```python
df = pd.read_csv('experiment_data.csv')
```

**CSV without headers**:
```python
df = pd.read_csv('data.csv', header=None, names=['group', 'value'])
```

**From command output**:
```python
import subprocess
result = subprocess.run(['benchmark', 'run'], capture_output=True, text=True)
data = [float(x) for x in result.stdout.strip().split('\n')]
```

**From multiple files**:
```python
import glob
files = glob.glob('experiment_*.csv')
df = pd.concat([pd.read_csv(f) for f in files], ignore_index=True)
```

## Usage Examples

### Example 1: Performance Hypothesis Testing

**User request**: "I think the new caching algorithm is faster than the old one. Can you verify?"

**Workflow**:

1. **Formulate Hypothesis**:
   - H₀: μ_new = μ_old (no difference in mean execution time)
   - H₁: μ_new < μ_old (new algorithm is faster, one-tailed)

2. **Ask for Significance Threshold**:
   ```
   "What significance threshold would you like to use?
   - α = 0.05 (standard)
   - α = 0.01 (strict) [RECOMMENDED for production decisions]
   - α = 0.10 (exploratory)"
   ```
   User selects: α = 0.01

3. **Design Experiment**:
   - Independent variable: Algorithm version (new vs old)
   - Dependent variable: Execution time (milliseconds)
   - Control: Same dataset, hardware, conditions
   - Sample size: 100 runs each (adequate power)

4. **Collect Data**:
   ```bash
   # Benchmark both algorithms
   python benchmark.py --algorithm=new --runs=100 > new_times.csv
   python benchmark.py --algorithm=old --runs=100 > old_times.csv
   ```

5. **Load and Validate Data**:
   ```python
   import pandas as pd
   import numpy as np
   from scipy import stats

   new_data = pd.read_csv('new_times.csv')['time']
   old_data = pd.read_csv('old_times.csv')['time']

   print(f"Sample sizes: n_new={len(new_data)}, n_old={len(old_data)}")
   print(f"Missing values: new={new_data.isnull().sum()}, old={old_data.isnull().sum()}")

   # Check normality
   _, p_new = stats.shapiro(new_data)
   _, p_old = stats.shapiro(old_data)
   print(f"Normality: new p={p_new:.4f}, old p={p_old:.4f}")

   # Check equal variance
   _, p_levene = stats.levene(new_data, old_data)
   print(f"Equal variance: p={p_levene:.4f}")
   ```

6. **Choose Test**:
   - Data is continuous, two independent groups
   - Both groups normally distributed (Shapiro p > 0.05)
   - Equal variance (Levene p > 0.05)
   - **Use: Independent samples t-test**

7. **Run Analysis**:
   ```python
   # Descriptive statistics
   print(f"New: M={new_data.mean():.2f}, SD={new_data.std():.2f}")
   print(f"Old: M={old_data.mean():.2f}, SD={old_data.std():.2f}")

   # T-test (one-tailed: new < old)
   t_stat, p_value_two = stats.ttest_ind(new_data, old_data)
   p_value = p_value_two / 2  # One-tailed

   # Effect size (Cohen's d)
   pooled_std = np.sqrt((new_data.var() + old_data.var()) / 2)
   cohens_d = (new_data.mean() - old_data.mean()) / pooled_std

   print(f"t = {t_stat:.3f}, p = {p_value:.4f}")
   print(f"Cohen's d = {cohens_d:.3f}")
   ```

8. **Interpret**:
   - If p < 0.01: "Reject H₀. New algorithm is significantly faster (p < 0.01)"
   - Report effect size: "Large effect size (d = -2.1) indicates substantial improvement"
   - Practical significance: "Average 22ms faster (33% improvement)"

9. **Document**: Store in `.claude/experiments/cache-performance-20241227/`

### Example 2: Bug Hypothesis Testing

**User request**: "I think the bug only occurs when the payload size is > 1MB. Can you test this?"

**Workflow**:

1. **Formulate Hypothesis**:
   - H₀: Error rate is independent of payload size
   - H₁: Error rate depends on payload size

2. **Ask for Significance Threshold**: α = 0.05

3. **Design**:
   - Categorize requests: Small (<1MB), Large (≥1MB)
   - Outcome: Success or Error
   - Collect data from logs or controlled test

4. **Collect Data**:
   ```bash
   # Parse logs
   grep "request_size\|status" app.log > requests.csv
   ```

5. **Validate and Create Contingency Table**:
   ```python
   import pandas as pd
   from scipy.stats import chi2_contingency

   df = pd.read_csv('requests.csv')
   df['size_category'] = df['size'].apply(lambda x: 'Large' if x >= 1e6 else 'Small')

   # Contingency table
   table = pd.crosstab(df['size_category'], df['status'])
   print(table)
   #              Error  Success
   # Large           45       55
   # Small           10      190
   ```

6. **Choose Test**: Chi-square test for independence

7. **Run Analysis**:
   ```python
   chi2, p_value, dof, expected = chi2_contingency(table)
   print(f"χ² = {chi2:.3f}, p = {p_value:.4f}, df = {dof}")
   print(f"Expected frequencies:\n{expected}")

   # Effect size (Cramér's V)
   n = table.sum().sum()
   cramers_v = np.sqrt(chi2 / n)
   print(f"Cramér's V = {cramers_v:.3f}")
   ```

8. **Interpret**:
   - "Reject H₀ (p < 0.001). Error rate significantly higher for large payloads"
   - "45% error rate for large vs 5% for small payloads"
   - "Strong association (Cramér's V = 0.52)"

### Example 3: System Behavior Analysis

**User request**: "Does increased server load affect response time?"

**Workflow**:

1. **Hypothesis**:
   - H₀: ρ = 0 (no correlation between load and response time)
   - H₁: ρ > 0 (positive correlation)

2. **Ask for α**: α = 0.05

3. **Design**:
   - Collect paired measurements: (load, response_time)
   - Time series data from monitoring

4. **Collect**:
   ```python
   df = pd.read_csv('metrics.csv', parse_dates=['timestamp'])
   # Columns: timestamp, load, response_time
   ```

5. **Validate**:
   ```python
   # Check for missing values
   print(df.isnull().sum())

   # Visualize relationship
   import matplotlib.pyplot as plt
   plt.scatter(df['load'], df['response_time'])
   plt.xlabel('Load')
   plt.ylabel('Response Time (ms)')
   plt.savefig('scatter.png')
   ```

6. **Choose Test**:
   - Check normality or use Spearman (robust to non-normality)
   - **Use: Spearman correlation + Linear regression**

7. **Run Analysis**:
   ```python
   from scipy import stats

   # Spearman correlation
   rho, p_value = stats.spearmanr(df['load'], df['response_time'])
   print(f"Spearman ρ = {rho:.3f}, p = {p_value:.4f}")

   # Linear regression for quantifying relationship
   slope, intercept, r_value, p_value_reg, std_err = stats.linregress(df['load'], df['response_time'])
   print(f"Slope = {slope:.3f} ms per load unit")
   print(f"R² = {r_value**2:.3f}")
   ```

8. **Interpret**:
   - "Strong positive correlation (ρ = 0.78, p < 0.001)"
   - "Each unit of load increases response time by ~12ms"
   - "Load explains 61% of variance in response time (R² = 0.61)"

### Example 4: A/B Testing

**User request**: "Which UI variant (A or B) leads to more conversions?"

**Workflow**:

1. **Hypothesis**:
   - H₀: p_A = p_B (conversion rates are equal)
   - H₁: p_A ≠ p_B (conversion rates differ)

2. **Ask for α**: α = 0.05

3. **Design**:
   - Random assignment to variants
   - Track conversions for each variant
   - Ensure adequate sample size (power analysis)

4. **Collect**:
   ```
   Variant A: 1250 visitors, 125 conversions (10.0%)
   Variant B: 1300 visitors, 169 conversions (13.0%)
   ```

5. **Choose Test**: Two-proportion z-test or chi-square

6. **Run Analysis**:
   ```python
   from statsmodels.stats.proportion import proportions_ztest

   counts = [125, 169]
   nobs = [1250, 1300]

   z_stat, p_value = proportions_ztest(counts, nobs)
   print(f"z = {z_stat:.3f}, p = {p_value:.4f}")

   # Effect size (difference in proportions)
   p_a = counts[0] / nobs[0]
   p_b = counts[1] / nobs[1]
   diff = p_b - p_a
   print(f"Difference: {diff:.3%}")

   # 95% Confidence interval for difference
   from statsmodels.stats.proportion import confint_proportions_2indep
   ci = confint_proportions_2indep(counts[0], nobs[0], counts[1], nobs[1])
   print(f"95% CI: [{ci[0]:.3%}, {ci[1]:.3%}]")
   ```

7. **Interpret**:
   - "Reject H₀ (p = 0.012). Variant B has significantly higher conversion rate"
   - "Absolute difference: +3.0 percentage points"
   - "Relative improvement: 30% increase"
   - "95% CI: [0.7%, 5.3%] - improvement is between 0.7% and 5.3%"

### Example 5: Multi-Factor Analysis

**User request**: "What factors influence customer churn?"

**Workflow**:

1. **Hypothesis**: Multiple variables affect churn rate

2. **Ask for α**: α = 0.01 (strict, given business importance)

3. **Design**:
   - Predictors: account_age, support_tickets, usage_frequency, payment_issues
   - Outcome: churned (0/1)
   - Use logistic regression

4. **Collect and Validate**:
   ```python
   df = pd.read_csv('customer_data.csv')
   print(df.describe())
   print(df.isnull().sum())

   # Check for multicollinearity
   print(df.corr())
   ```

5. **Run Logistic Regression**:
   ```python
   import statsmodels.api as sm

   X = df[['account_age', 'support_tickets', 'usage_frequency', 'payment_issues']]
   y = df['churned']
   X = sm.add_constant(X)

   model = sm.Logit(y, X).fit()
   print(model.summary())
   ```

6. **Interpret**:
   ```python
   # Check p-values for each predictor
   for var, p in zip(X.columns, model.pvalues):
       sig = "***" if p < 0.01 else ("**" if p < 0.05 else "")
       print(f"{var}: p={p:.4f} {sig}")

   # Odds ratios
   odds_ratios = np.exp(model.params)
   print(f"\nOdds Ratios:\n{odds_ratios}")
   ```

7. **Results**:
   - "Support tickets: OR=1.45, p<0.001 - Each ticket increases churn odds by 45%"
   - "Payment issues: OR=3.2, p<0.001 - Payment issues triple churn odds"
   - "Usage frequency: OR=0.85, p=0.002 - Higher usage reduces churn"
   - "Account age: OR=1.01, p=0.45 - No significant effect"

## User Interaction Points

### Critical: Significance Threshold

**ALWAYS ASK** before collecting data or running analysis:

```
"What significance threshold (α) would you like to use for this hypothesis test?

- α = 0.05 (standard) - 5% risk of false positive, most common in research
- α = 0.01 (strict) - 1% risk of false positive, recommended for important decisions
- α = 0.10 (exploratory) - 10% risk of false positive, for preliminary investigation

Choosing α upfront prevents p-hacking and ensures statistical rigor."
```

### Data Source

```
"Where is your data located?

1. File path - I'll read from CSV, JSON, or other format
2. Command output - I'll run commands to collect data
3. Direct input - You'll provide the data directly
4. Need to collect - I'll help design data collection"
```

### Sample Size

```
"How many samples would you like to collect?

For adequate statistical power, I recommend:
- Small effect (d=0.2): ~400 per group
- Medium effect (d=0.5): ~64 per group
- Large effect (d=0.8): ~26 per group

More samples increase power but take longer to collect."
```

### Storage Location

```
"Where should I store this experiment?

1. Local (.claude/experiments/) - Project-specific experiment
2. Global (~/.claude/experiments/) - Cross-project knowledge

Both use the same structured format for reproducibility."
```

## Experiment Storage Format

### Directory Structure

```
.claude/experiments/exp-<name>-<timestamp>/
├── metadata.json          # Experiment parameters
├── hypothesis.md          # Detailed hypothesis
├── data/
│   ├── raw/              # Original data files
│   │   ├── group_a.csv
│   │   └── group_b.csv
│   └── processed/        # Cleaned data
│       └── combined.csv
├── analysis/
│   ├── statistics.json   # Numerical results
│   ├── analysis.py       # Generated analysis script
│   └── plots/            # Visualizations
│       ├── distribution.png
│       └── comparison.png
└── results.md            # Final report
```

### metadata.json

```json
{
  "experiment_id": "exp-cache-performance-20241227-153022",
  "created_at": "2024-12-27T15:30:22Z",
  "status": "completed",
  "hypothesis": {
    "null": "μ_new = μ_old",
    "alternative": "μ_new < μ_old",
    "description": "New caching algorithm has equal or worse performance than old algorithm"
  },
  "parameters": {
    "significance_level": 0.01,
    "power": 0.80,
    "effect_size": "medium",
    "sample_size_per_group": 100
  },
  "design": {
    "type": "independent_groups",
    "groups": ["new_algorithm", "old_algorithm"],
    "dependent_variable": "execution_time_ms",
    "independent_variable": "algorithm_version"
  },
  "data_sources": [
    "data/raw/new_algorithm.csv",
    "data/raw/old_algorithm.csv"
  ],
  "statistical_test": "independent_t_test",
  "tags": ["performance", "caching", "optimization"]
}
```

### hypothesis.md

```markdown
# Hypothesis: New Caching Algorithm Performance

## Research Question
Is the new caching algorithm faster than the old algorithm?

## Null Hypothesis (H₀)
The mean execution time of the new algorithm equals the mean execution time of the old algorithm.

**Formal**: μ_new = μ_old

## Alternative Hypothesis (H₁)
The mean execution time of the new algorithm is less than the old algorithm (one-tailed test).

**Formal**: μ_new < μ_old

## Significance Level
α = 0.01 (strict threshold for production deployment decision)

## Variables

### Independent Variable
- **Name**: Algorithm version
- **Type**: Categorical (2 levels)
- **Levels**: new_algorithm, old_algorithm

### Dependent Variable
- **Name**: Execution time
- **Type**: Continuous
- **Unit**: milliseconds (ms)
- **Measurement**: Wall-clock time for cache lookup operation

### Control Variables
- Same dataset (10,000 random keys)
- Same hardware (AWS t3.medium instance)
- Same environment (no other processes)
- Same load (sequential, not parallel)

## Expected Outcome
If H₁ is supported, we expect to see statistically significant reduction in execution time (p < 0.01) with at least medium effect size (d > 0.5).
```

### results.md

```markdown
# Experiment Results: Cache Performance Comparison

**Experiment ID**: exp-cache-performance-20241227-153022
**Date**: 2024-12-27
**Status**: ✓ Completed
**Significance Level**: α = 0.01

## Summary
The new caching algorithm demonstrates statistically significant and practically meaningful performance improvement over the old algorithm.

## Data Quality Assessment

✓ **Sample Size**: n_new = 100, n_old = 100 (adequate for medium effect)
✓ **Missing Values**: 0 in both groups
✓ **Normality**: Both groups normally distributed (Shapiro-Wilk p > 0.05)
✓ **Equal Variance**: Levene's test p = 0.32 (assumption met)
✓ **Outliers**: 2 outliers detected and removed (>3 SD from mean)
✓ **Independence**: Random sampling confirmed

## Descriptive Statistics

| Group | n | Mean (ms) | SD (ms) | Median (ms) | Min | Max | 95% CI |
|-------|---|-----------|---------|-------------|-----|-----|---------|
| New   | 100 | 45.3 | 8.2 | 44.1 | 32.0 | 68.0 | [43.7, 46.9] |
| Old   | 100 | 67.8 | 12.4 | 66.5 | 48.0 | 98.0 | [65.3, 70.3] |

**Difference**: -22.5 ms (33% improvement)

## Statistical Test: Independent Samples T-Test

**Test**: Two-sample t-test (one-tailed)
**Assumption Checks**: All assumptions met (see Data Quality above)

**Results**:
- **Test Statistic**: t(198) = -15.23
- **P-value**: < 0.001
- **Decision**: REJECT null hypothesis
- **95% CI for difference**: [-25.8, -19.2] ms

## Effect Size

**Cohen's d**: 2.14 (very large effect)

**Interpretation**: The standardized difference between groups is 2.14 standard deviations, indicating a very substantial practical effect.

## Interpretation

✓ **Statistical Significance**: p < 0.001 < α = 0.01
✓ **Practical Significance**: 22.5 ms improvement (33% faster)
✓ **Effect Size**: Very large (Cohen's d = 2.14)
✓ **Confidence Interval**: We can be 95% confident the true improvement is between 19.2 and 25.8 ms

**Conclusion**: The new caching algorithm is significantly faster than the old algorithm. This difference is extremely unlikely to occur by chance (p < 0.001) and represents a very large and practically meaningful improvement.

## Recommendations

1. ✓ **Deploy new algorithm** - Evidence strongly supports deployment
2. Monitor production metrics for 2 weeks post-deployment
3. Document performance baseline for future comparisons
4. Consider applying similar optimization to related components

## Visualizations

![Distribution Comparison](analysis/plots/distribution.png)
![Box Plot Comparison](analysis/plots/comparison.png)

## Artifacts

- **Raw Data**: `data/raw/new_algorithm.csv`, `data/raw/old_algorithm.csv`
- **Processed Data**: `data/processed/combined.csv`
- **Analysis Script**: `analysis/analysis.py`
- **Statistics**: `analysis/statistics.json`
```

### statistics.json

```json
{
  "experiment_id": "exp-cache-performance-20241227-153022",
  "analysis_timestamp": "2024-12-27T15:45:10Z",
  "descriptive_statistics": {
    "new_algorithm": {
      "n": 100,
      "mean": 45.3,
      "std": 8.2,
      "median": 44.1,
      "min": 32.0,
      "max": 68.0,
      "q1": 40.2,
      "q3": 50.1,
      "ci_95_lower": 43.7,
      "ci_95_upper": 46.9
    },
    "old_algorithm": {
      "n": 100,
      "mean": 67.8,
      "std": 12.4,
      "median": 66.5,
      "min": 48.0,
      "max": 98.0,
      "q1": 60.3,
      "q3": 75.2,
      "ci_95_lower": 65.3,
      "ci_95_upper": 70.3
    }
  },
  "assumption_checks": {
    "normality": {
      "test": "shapiro_wilk",
      "new_algorithm": {
        "statistic": 0.987,
        "p_value": 0.124
      },
      "old_algorithm": {
        "statistic": 0.982,
        "p_value": 0.089
      },
      "conclusion": "both_normal"
    },
    "equal_variance": {
      "test": "levene",
      "statistic": 0.983,
      "p_value": 0.323,
      "conclusion": "equal_variance"
    },
    "outliers": {
      "method": "zscore",
      "threshold": 3,
      "removed": 2
    }
  },
  "statistical_test": {
    "test_name": "independent_t_test",
    "test_type": "one_tailed",
    "direction": "less_than",
    "statistic": -15.234,
    "p_value": 0.00001,
    "degrees_of_freedom": 198,
    "confidence_level": 0.95,
    "confidence_interval": {
      "lower": -25.8,
      "upper": -19.2,
      "unit": "ms"
    }
  },
  "effect_size": {
    "cohens_d": 2.14,
    "interpretation": "very_large",
    "pooled_std": 10.5
  },
  "conclusion": {
    "reject_null": true,
    "significance_level": 0.01,
    "p_value": 0.00001,
    "effect_size_category": "very_large",
    "practical_significance": true,
    "interpretation": "The new algorithm is significantly faster than the old algorithm with very large effect size."
  }
}
```

## Command Reference

### Data Quality Checks

**Missing Values**:
```python
import pandas as pd
df = pd.read_csv('data.csv')
print(df.isnull().sum())
print(df.isnull().sum() / len(df) * 100)  # Percentage
```

**Descriptive Statistics**:
```python
print(df.describe())
print(df.groupby('group')['value'].describe())
```

**Normality Tests**:
```python
from scipy import stats

# Shapiro-Wilk (n < 5000)
stat, p = stats.shapiro(data)
print(f"Shapiro-Wilk: W={stat:.4f}, p={p:.4f}")

# Kolmogorov-Smirnov (n >= 5000)
stat, p = stats.kstest(data, 'norm')
print(f"K-S: D={stat:.4f}, p={p:.4f}")

# Visual check
import matplotlib.pyplot as plt
stats.probplot(data, dist="norm", plot=plt)
plt.show()
```

**Outlier Detection**:
```python
import numpy as np

# IQR method
Q1, Q3 = df['value'].quantile([0.25, 0.75])
IQR = Q3 - Q1
outliers = (df['value'] < Q1 - 1.5*IQR) | (df['value'] > Q3 + 1.5*IQR)
print(f"Outliers: {outliers.sum()}")

# Z-score method
z_scores = np.abs(stats.zscore(df['value']))
outliers_z = z_scores > 3
print(f"Outliers (|z| > 3): {outliers_z.sum()}")
```

**Variance Checks**:
```python
# Levene's test
stat, p = stats.levene(group1, group2)
print(f"Levene: F={stat:.4f}, p={p:.4f}")

# Bartlett's test (assumes normality)
stat, p = stats.bartlett(group1, group2)
print(f"Bartlett: χ²={stat:.4f}, p={p:.4f}")
```

### Statistical Test Selection Decision Tree

```python
def select_test(data_type, n_groups, distribution, paired=False):
    """
    Select appropriate statistical test.

    Parameters:
    - data_type: 'continuous', 'categorical', 'ordinal'
    - n_groups: number of groups/conditions
    - distribution: 'normal', 'non_normal'
    - paired: True if observations are matched/paired
    """

    if data_type == 'continuous':
        if n_groups == 1:
            return "one_sample_t_test" if distribution == 'normal' else "wilcoxon_signed_rank"
        elif n_groups == 2:
            if paired:
                return "paired_t_test" if distribution == 'normal' else "wilcoxon_signed_rank"
            else:
                return "independent_t_test" if distribution == 'normal' else "mann_whitney_u"
        elif n_groups > 2:
            if paired:
                return "repeated_measures_anova" if distribution == 'normal' else "friedman"
            else:
                return "one_way_anova" if distribution == 'normal' else "kruskal_wallis"

    elif data_type == 'categorical':
        return "chi_square" if expected_freq_ok else "fisher_exact"

    elif data_type == 'ordinal':
        if n_groups == 2:
            return "mann_whitney_u" if not paired else "wilcoxon_signed_rank"
        else:
            return "kruskal_wallis" if not paired else "friedman"

    return "consult_statistician"
```

### Complete Analysis Template

```python
#!/usr/bin/env python3
"""
Experiment: {experiment_id}
Statistical analysis for hypothesis testing
Generated by Claude Code scientific-method skill
"""

import pandas as pd
import numpy as np
from scipy import stats
import matplotlib.pyplot as plt
import seaborn as sns
import json
from datetime import datetime

# ============================================
# CONFIGURATION
# ============================================
ALPHA = 0.01  # Significance threshold
EXPERIMENT_ID = "exp-cache-performance-20241227-153022"
DATA_FILE_1 = "data/raw/new_algorithm.csv"
DATA_FILE_2 = "data/raw/old_algorithm.csv"

# ============================================
# LOAD DATA
# ============================================
print("="*50)
print("LOADING DATA")
print("="*50)

df1 = pd.read_csv(DATA_FILE_1)
df2 = pd.read_csv(DATA_FILE_2)

group1 = df1['execution_time']
group2 = df2['execution_time']

print(f"Group 1 (new): n={len(group1)}")
print(f"Group 2 (old): n={len(group2)}")

# ============================================
# DATA QUALITY CHECKS
# ============================================
print("\n" + "="*50)
print("DATA QUALITY CHECKS")
print("="*50)

# Missing values
print(f"\nMissing values:")
print(f"  Group 1: {group1.isnull().sum()}")
print(f"  Group 2: {group2.isnull().sum()}")

# Descriptive statistics
print(f"\nDescriptive Statistics:")
print(f"\nGroup 1 (new):")
print(f"  Mean: {group1.mean():.2f}")
print(f"  SD: {group1.std():.2f}")
print(f"  Median: {group1.median():.2f}")
print(f"  Range: [{group1.min():.2f}, {group1.max():.2f}]")

print(f"\nGroup 2 (old):")
print(f"  Mean: {group2.mean():.2f}")
print(f"  SD: {group2.std():.2f}")
print(f"  Median: {group2.median():.2f}")
print(f"  Range: [{group2.min():.2f}, {group2.max():.2f}]")

# Normality test
print(f"\nNormality Tests (Shapiro-Wilk):")
stat1, p1 = stats.shapiro(group1)
stat2, p2 = stats.shapiro(group2)
print(f"  Group 1: W={stat1:.4f}, p={p1:.4f} {'✓ Normal' if p1 > 0.05 else '✗ Non-normal'}")
print(f"  Group 2: W={stat2:.4f}, p={p2:.4f} {'✓ Normal' if p2 > 0.05 else '✗ Non-normal'}")

# Equal variance test
print(f"\nEqual Variance Test (Levene):")
stat_lev, p_lev = stats.levene(group1, group2)
print(f"  F={stat_lev:.4f}, p={p_lev:.4f} {'✓ Equal variance' if p_lev > 0.05 else '✗ Unequal variance'}")

# Outliers
print(f"\nOutlier Detection (|z| > 3):")
z1 = np.abs(stats.zscore(group1))
z2 = np.abs(stats.zscore(group2))
outliers1 = (z1 > 3).sum()
outliers2 = (z2 > 3).sum()
print(f"  Group 1: {outliers1} outliers")
print(f"  Group 2: {outliers2} outliers")

# ============================================
# STATISTICAL TEST
# ============================================
print("\n" + "="*50)
print("STATISTICAL TEST")
print("="*50)

# Independent t-test
t_stat, p_value_two = stats.ttest_ind(group1, group2, equal_var=(p_lev > 0.05))
p_value = p_value_two / 2  # One-tailed test

print(f"\nIndependent Samples T-Test (one-tailed):")
print(f"  t-statistic: {t_stat:.3f}")
print(f"  p-value: {p_value:.6f}")
print(f"  df: {len(group1) + len(group2) - 2}")
print(f"  Significance level: α = {ALPHA}")

# Effect size (Cohen's d)
pooled_std = np.sqrt(((len(group1)-1)*group1.var() + (len(group2)-1)*group2.var()) / (len(group1)+len(group2)-2))
cohens_d = (group1.mean() - group2.mean()) / pooled_std

print(f"\nEffect Size (Cohen's d): {cohens_d:.3f}")
if abs(cohens_d) < 0.2:
    effect_interp = "negligible"
elif abs(cohens_d) < 0.5:
    effect_interp = "small"
elif abs(cohens_d) < 0.8:
    effect_interp = "medium"
else:
    effect_interp = "large"
print(f"  Interpretation: {effect_interp}")

# Confidence interval
se = pooled_std * np.sqrt(1/len(group1) + 1/len(group2))
df = len(group1) + len(group2) - 2
t_crit = stats.t.ppf(0.975, df)
ci_lower = (group1.mean() - group2.mean()) - t_crit * se
ci_upper = (group1.mean() - group2.mean()) + t_crit * se
print(f"\n95% Confidence Interval for difference: [{ci_lower:.2f}, {ci_upper:.2f}]")

# ============================================
# CONCLUSION
# ============================================
print("\n" + "="*50)
print("CONCLUSION")
print("="*50)

if p_value < ALPHA:
    print(f"\n✓ REJECT null hypothesis (p={p_value:.6f} < α={ALPHA})")
    print(f"  The new algorithm IS significantly faster than the old algorithm.")
else:
    print(f"\n✗ FAIL TO REJECT null hypothesis (p={p_value:.6f} >= α={ALPHA})")
    print(f"  Insufficient evidence that the new algorithm is faster.")

print(f"\nPractical Significance:")
diff = group1.mean() - group2.mean()
pct_change = (diff / group2.mean()) * 100
print(f"  Mean difference: {diff:.2f} ms ({pct_change:.1f}%)")
print(f"  Effect size: {effect_interp} (d={cohens_d:.3f})")

# ============================================
# SAVE RESULTS
# ============================================
results = {
    "experiment_id": EXPERIMENT_ID,
    "timestamp": datetime.now().isoformat(),
    "descriptive_statistics": {
        "group1": {
            "n": int(len(group1)),
            "mean": float(group1.mean()),
            "std": float(group1.std()),
            "median": float(group1.median()),
            "min": float(group1.min()),
            "max": float(group1.max())
        },
        "group2": {
            "n": int(len(group2)),
            "mean": float(group2.mean()),
            "std": float(group2.std()),
            "median": float(group2.median()),
            "min": float(group2.min()),
            "max": float(group2.max())
        }
    },
    "assumptions": {
        "normality_group1_p": float(p1),
        "normality_group2_p": float(p2),
        "equal_variance_p": float(p_lev)
    },
    "test_results": {
        "test": "independent_t_test",
        "t_statistic": float(t_stat),
        "p_value": float(p_value),
        "alpha": ALPHA,
        "reject_null": bool(p_value < ALPHA),
        "cohens_d": float(cohens_d),
        "ci_95_lower": float(ci_lower),
        "ci_95_upper": float(ci_upper)
    }
}

with open("analysis/statistics.json", "w") as f:
    json.dump(results, f, indent=2)

print(f"\nResults saved to analysis/statistics.json")

# ============================================
# VISUALIZATIONS
# ============================================
print("\n" + "="*50)
print("GENERATING VISUALIZATIONS")
print("="*50)

# Create figure with subplots
fig, axes = plt.subplots(2, 2, figsize=(12, 10))

# 1. Box plot
data_combined = pd.DataFrame({
    'Group': ['New']*len(group1) + ['Old']*len(group2),
    'Value': list(group1) + list(group2)
})
sns.boxplot(data=data_combined, x='Group', y='Value', ax=axes[0, 0])
axes[0, 0].set_title('Distribution Comparison (Box Plot)')
axes[0, 0].set_ylabel('Execution Time (ms)')

# 2. Histogram
axes[0, 1].hist(group1, alpha=0.5, label='New', bins=20)
axes[0, 1].hist(group2, alpha=0.5, label='Old', bins=20)
axes[0, 1].set_title('Distribution Comparison (Histogram)')
axes[0, 1].set_xlabel('Execution Time (ms)')
axes[0, 1].set_ylabel('Frequency')
axes[0, 1].legend()

# 3. Q-Q plot for Group 1
stats.probplot(group1, dist="norm", plot=axes[1, 0])
axes[1, 0].set_title('Q-Q Plot: Group 1 (New)')

# 4. Q-Q plot for Group 2
stats.probplot(group2, dist="norm", plot=axes[1, 1])
axes[1, 1].set_title('Q-Q Plot: Group 2 (Old)')

plt.tight_layout()
plt.savefig('analysis/plots/comprehensive_analysis.png', dpi=150)
print("Saved: analysis/plots/comprehensive_analysis.png")

plt.close()

print("\n" + "="*50)
print("ANALYSIS COMPLETE")
print("="*50)
```

## Typical Workflow

When conducting an experiment, I follow this systematic workflow:

1. **Understand Problem** → Listen to your question and identify what needs empirical testing
2. **Formulate Hypotheses** → Create clear null and alternative hypotheses
3. **Design Experiment** → Plan variables, controls, and data collection
4. **Ask for α** → Get significance threshold from you BEFORE data collection
5. **Collect Data** → Gather data via files, commands, or manual input
6. **Validate Data** → Check quality, completeness, distribution, outliers
7. **Select Test** → Choose appropriate test based on data characteristics
8. **Run Analysis** → Execute statistical test, calculate metrics
9. **Interpret Results** → Compare p-value to α, assess effect size
10. **Document** → Store complete experiment record for reproducibility

## Troubleshooting

| Issue | Diagnosis | Solution |
|-------|-----------|----------|
| **Small sample size** | n < 30 per group | Use non-parametric tests (Mann-Whitney, Kruskal-Wallis) or collect more data |
| **Non-normal distribution** | Shapiro-Wilk p < 0.05 | Use non-parametric alternatives or try data transformation (log, sqrt) |
| **Unequal variances** | Levene's p < 0.05 | Use Welch's t-test (equal_var=False) instead of Student's t-test |
| **Missing data** | isnull().sum() > 0 | Impute (mean, median) for small amounts; collect more for large amounts |
| **Outliers** | |z| > 3 or IQR method | Investigate cause; remove if justified (document); use robust methods |
| **Multiple comparisons** | Testing many hypotheses | Apply Bonferroni correction: α_corrected = α / n_tests |
| **Low statistical power** | Failing to detect real effects | Increase sample size or use effect size for power analysis |
| **Violated assumptions** | Parametric test assumptions not met | Switch to non-parametric test or robust alternative |
| **High p-value but large effect** | p >= α but large Cohen's d | Increase sample size; effect exists but not enough power to detect |
| **Small p-value but tiny effect** | p < α but Cohen's d < 0.2 | Statistically significant but not practically meaningful |

## Best Practices

1. **Pre-register hypotheses** - State H₀ and H₁ before seeing data
2. **Ask for α upfront** - Prevents p-hacking and ensures rigor
3. **Check all assumptions** - Don't blindly apply tests without validation
4. **Report effect sizes** - Statistical significance ≠ practical importance
5. **Use visualizations** - Plots communicate findings better than numbers alone
6. **Document thoroughly** - Record everything for reproducibility
7. **Consider context** - Statistical significance must be interpreted in domain context
8. **Avoid multiple testing pitfalls** - Apply corrections when testing many hypotheses
9. **Store raw data** - Keep original data separate from processed
10. **Never modify hypotheses post-hoc** - Changing H₁ after seeing data invalidates results
11. **Report confidence intervals** - More informative than p-values alone
12. **Use appropriate tests** - Parametric vs non-parametric based on data characteristics

## Common Issues and Patterns

### When to Use Parametric vs Non-Parametric

**Use Parametric Tests When**:
- Data is approximately normally distributed (Shapiro-Wilk p > 0.05)
- Sample size is adequate (n >= 30 per group often sufficient by CLT)
- Variances are equal across groups (for t-tests, ANOVA)
- You want maximum statistical power

**Use Non-Parametric Tests When**:
- Data is clearly non-normal (skewed, outliers)
- Sample size is small (n < 30)
- Data is ordinal rather than interval/ratio
- Assumptions of parametric tests violated

### Interpreting Confidence Intervals

**95% CI for difference: [-25.8, -19.2] ms**

Interpretation:
- We are 95% confident the true difference lies in this range
- Since the interval doesn't contain 0, the difference is significant
- The effect is at least 19.2 ms and at most 25.8 ms
- Provides more information than p-value alone

### Understanding Effect Sizes

**Cohen's d Guidelines**:
- |d| < 0.2: Negligible effect
- 0.2 <= |d| < 0.5: Small effect
- 0.5 <= |d| < 0.8: Medium effect
- |d| >= 0.8: Large effect

**Eta-squared (η²) for ANOVA**:
- η² < 0.01: Small effect
- 0.01 <= η² < 0.06: Medium effect
- η² >= 0.14: Large effect

**Cramér's V for Chi-square**:
- V < 0.1: Small association
- 0.1 <= V < 0.3: Medium association
- V >= 0.5: Large association

### Power Analysis and Sample Size

**Before Experiment** (a priori):
```python
from statsmodels.stats.power import tt_ind_solve_power

# Calculate required sample size
n = tt_ind_solve_power(effect_size=0.5, alpha=0.05, power=0.80)
print(f"Required n per group: {n:.0f}")
```

**After Experiment** (post-hoc):
```python
from statsmodels.stats.power import ttest_power

# Calculate achieved power
power = ttest_power(effect_size=cohens_d, nobs=len(group1), alpha=0.05)
print(f"Statistical power: {power:.3f}")
```

**Recommended Power**: 0.80 (80% chance of detecting true effect)

### Multiple Testing Corrections

When testing multiple hypotheses, adjust α to control family-wise error rate:

**Bonferroni Correction** (conservative):
```python
n_tests = 5
alpha_corrected = 0.05 / n_tests  # = 0.01
```

**Holm-Bonferroni** (less conservative):
```python
from statsmodels.stats.multitest import multipletests

p_values = [0.001, 0.023, 0.041, 0.067, 0.12]
reject, p_corrected, _, _ = multipletests(p_values, alpha=0.05, method='holm')
```

**False Discovery Rate (FDR)** (for many tests):
```python
reject, p_corrected, _, _ = multipletests(p_values, alpha=0.05, method='fdr_bh')
```

## Permission and Environment Notes

**Python Libraries Required**:
- pandas, numpy, scipy (core)
- matplotlib, seaborn (visualization)
- statsmodels (advanced statistics)

**Installation** (not automatic):
```bash
pip install pandas numpy scipy matplotlib seaborn statsmodels
```

**File Permissions**:
- Need write access to create experiment directories
- `.claude/experiments/` (local) or `~/.claude/experiments/` (global)

**No Special Privileges Needed**:
- All statistical analysis runs in user space
- No sudo required

## Related Skills

This skill integrates with:
- **port_debug**: Collect network performance metrics for testing
- **dmesg_analysis**: Analyze kernel performance data
- **git_history**: Correlate code changes with performance metrics
- **sysctl_tuning**: Test impact of system parameter changes

