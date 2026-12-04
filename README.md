# Risk Portfolio Analytics

**A Data-Driven Approach to Loan Portfolio Monitoring and Risk Analysis**

## Project Overview

This project focuses on analyzing loan portfolio performance and identifying potential credit risk indicators using data analytics techniques.

By leveraging SQL, Python, and Microsoft Excel, this project covers the end-to-end analytical process, including data extraction, data cleaning, data transformation, data integration, and exploratory analysis.

The analysis aims to generate meaningful business insights into loan portfolio performance, borrower characteristics, loan distribution, and credit risk patterns. Tableau is also utilized to develop interactive dashboards for data visualization and business intelligence.

## Business Objectives

The primary objectives of this project are:

- Analyze overall loan portfolio performance and distribution.
- Monitor loan status and identify potential credit risk patterns.
- Evaluate portfolio risk across different loan grades and borrower segments.
- Analyze loan trends over monthly and yearly periods.
- Identify key indicators that may influence loan portfolio quality.
- Develop interactive dashboards to support data-driven decision-making.

## Tools & Technologies

| Tool | Purpose |
|---|---|
| PostgreSQL | Database management and data storage |
| SQL | Data extraction, transformation, aggregation, and analysis |
| Python | Data processing, exploratory data analysis, and analytical calculations |
| Pandas | Data manipulation and analysis |
| Microsoft Excel | Data analysis, reporting, and validation |
| Tableau | Interactive dashboard and data visualization |
| Jupyter Notebook | Analytical workflow and documentation |
| Git & GitHub | Version control and project documentation |

## Dataset Overview

This project uses loan-level data containing approximately **396,022 records**.

The dataset includes information related to:

- Loan amount and interest rate
- Loan term and installment
- Borrower annual income
- Employment length
- Credit grade and sub-grade
- Debt-to-income ratio (DTI)
- Home ownership
- Loan purpose
- Loan status
- Loan issuance date
- Credit history indicators

These variables are used to examine loan portfolio composition, performance, and risk characteristics.

*Note: Dataset attribution, licensing, and source information should be documented here.*

## Project Workflow

The project follows a structured analytical workflow:

### 1. Data Collection
- Obtain the loan dataset.
- Review the dataset structure, attributes, and data types.
- Identify relevant variables for portfolio and credit risk analysis.

### 2. Data Cleaning & Preparation
- Handle missing and inconsistent values.
- Standardize data formats and categorical variables.
- Perform data validation and quality checks.
- Prepare a cleaned dataset for further analysis.

### 3. Database Development (PostgreSQL)
- Create database schemas and staging tables.
- Import the cleaned loan dataset into PostgreSQL.
- Develop dimension tables and fact tables.
- Build analytical views to support reporting and analysis.

### 4. Data Analysis (SQL & Python)
- Analyze loan portfolio distribution.
- Evaluate loan status and portfolio performance.
- Examine risk distribution by loan grade and borrower segments.
- Analyze monthly and yearly portfolio trends.
- Generate analytical summaries and supporting metrics.

### 5. Reporting & Visualization
- Develop analytical reports using Microsoft Excel.
- Create interactive dashboards using Tableau.
- Present key performance indicators and risk-related insights.

### 6. Business Insights
- Interpret analytical findings.
- Identify significant portfolio patterns.
- Develop recommendations based on the analysis.

## Key Analytical Areas

The project explores several areas of loan portfolio analytics:

| Analytical Area | Focus |
|---|---|
| Portfolio Overview | Total loans, loan amount, and portfolio composition |
| Loan Performance | Distribution of loan statuses |
| Credit Grade Analysis | Risk distribution across loan grades |
| Exposure Analysis | Loan exposure across different segments |
| Borrower Segmentation | Analysis by income, employment, and home ownership |
| Portfolio Trends | Monthly and yearly loan trends |
| Loan Purpose Analysis | Loan distribution by borrowing purpose |

## Repository Structure

```text
Risk-Portfolio-Analytics/
│
├── data/
│   ├── raw/
│   └── processed/
│
├── sql/
│   ├── 01_schemas.sql
│   ├── 02_staging.sql
│   ├── 03_dimensions.sql
│   └── 04_fact_tables.sql
│
├── notebooks/
│   ├── 01_data_exploration.ipynb
│   ├── 02_data_cleaning.ipynb
│   └── 03_risk_analysis.ipynb
│
├── python/
│   └── analysis.py
│
├── excel/
│
├── tableau/
│
├── reports/
│
├── .gitignore
├── requirements.txt
└── README.md
```

*Note: The directory structure above represents the intended project organization and should be adjusted to match the actual repository files.*

## Key Findings & Business Insights

This section will present the key findings derived from the SQL queries, Python analysis, and Tableau dashboard.

Planned analysis includes:

- Loan portfolio composition and concentration.
- Credit grade distribution and associated risk patterns.
- Loan exposure across borrower segments.
- Monthly and yearly portfolio performance.
- Loan status distribution and portfolio quality indicators.

*Detailed findings and recommendations will be added after the analytical results are finalized.*

## Dashboard Preview

Tableau dashboard previews will be added here.

<!-- Add dashboard screenshots here -->

## Project Deliverables

- SQL scripts for database development and analytical queries.
- Python notebooks and scripts for data processing and analysis.
- Excel reports and analytical summaries.
- Tableau dashboards and visualizations.
- Business insights and risk analysis documentation.

## Disclaimer

This project is developed for educational and portfolio purposes. The analysis is based on historical loan data and does not represent actual credit decisions or official risk assessments from any financial institution.

The findings should be interpreted within the limitations of the available dataset.

## Author

**Denta Septyan Afandi**

Informatics Graduate | Data Analytics | Risk & Portfolio Analytics

Interested in data analytics, business intelligence, and data-driven decision-making.

- GitHub: [Your GitHub Profile](https://github.com/yourusername)
- LinkedIn: [Your LinkedIn Profile](https://www.linkedin.com/)

---

*Turning data into meaningful insights.*