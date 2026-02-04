const form = document.getElementById("rebalance-form");
const valueAEl = document.getElementById("valueA");
const valueBEl = document.getElementById("valueB");
const totalValueEl = document.getElementById("totalValue");
const targetValueEl = document.getElementById("targetValue");
const planEl = document.getElementById("plan");

const formatCurrency = (value) =>
  new Intl.NumberFormat("en-US", {
    style: "currency",
    currency: "USD",
    maximumFractionDigits: 2,
  }).format(value);

const formatAmount = (value) =>
  new Intl.NumberFormat("en-US", {
    maximumFractionDigits: 4,
  }).format(value);

const buildPlan = (data) => {
  if (data.action !== "swap" || !data.tokenIn) {
    return "Deposit is already aligned with the target weight. No swap required.";
  }

  return `Swap ${formatAmount(data.amountIn)} of ${data.tokenIn} into ${data.tokenOut} to match the target ratio.`;
};

const submitForm = async (event) => {
  event?.preventDefault();

  const formData = new FormData(form);
  const payload = Object.fromEntries(formData.entries());

  try {
    const response = await fetch("/api/rebalance", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });

    if (!response.ok) {
      const error = await response.json();
      planEl.textContent = error.error || "Unable to calculate rebalancing.";
      return;
    }

    const data = await response.json();

    valueAEl.textContent = formatCurrency(data.valueA);
    valueBEl.textContent = formatCurrency(data.valueB);
    totalValueEl.textContent = formatCurrency(data.totalValue);
    targetValueEl.textContent = formatCurrency(data.desiredValueA);
    planEl.textContent = buildPlan(data);
  } catch (error) {
    planEl.textContent = "Network error while calculating rebalancing.";
  }
};

form.addEventListener("submit", submitForm);
submitForm();
