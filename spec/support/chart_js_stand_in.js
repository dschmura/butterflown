// Stands in for Chart.js 4, which isn't pinned under test. `shown` says what the last update drew;
// `startedOver` names the series it drew from nothing, not from their old numbers.
export const registerables = []

const SHIPPED = { display: true, position: "top", align: "center", onClick() {}, labels: { boxWidth: 40 }, title: { text: "" } }
const SHIPPED_FOR_PIES = { labels: { padding: 10 } }

export class Chart {
  static registry = {
    getPlugin: () => ({ defaults: SHIPPED }),
    getController: (type) => ({ overrides: type === "pie" ? { plugins: { legend: SHIPPED_FOR_PIES } } : undefined })
  }
  static defaults = { plugins: { legend: { ...SHIPPED, ...window.legendDefaults } } }
  static overrides = { pie: { plugins: { legend: { ...SHIPPED_FOR_PIES, ...window.pieLegendDefaults } } } }
  static register() {}

  #series = new WeakMap()
  #hiddenSlices = new Set()
  #drawnBefore = new WeakSet()

  constructor(canvas, { type, data, options }) {
    this.canvas = canvas
    this.data = data
    this.bySlice = ["pie", "doughnut", "polarArea"].includes(type)
    const labels = { generateLabels: () => this.entries }
    // As in Chart.js, `true` is a legend with the defaults, but it reads back as `true`.
    const legend = options.plugins?.legend === true ? true
      : { ...Chart.defaults.plugins.legend, ...Chart.overrides[type]?.plugins.legend, ...options.plugins?.legend, labels }
    this.options = { ...options, plugins: { ...options.plugins, legend } }
    this.resize()
    this.update()
    window.drawn = this
  }

  get entries() {
    const { labels, datasets } = this.data
    if (this.bySlice) return labels.map((text, index) => ({ text, index, hidden: !this.getDataVisibility(index) }))

    return datasets.map(({ label, backgroundColor, borderColor }, datasetIndex) => ({
      text: label, datasetIndex, hidden: !this.isDatasetVisible(datasetIndex),
      fillStyle: backgroundColor, strokeStyle: borderColor
    }))
  }

  isDatasetVisible(i) { return this.#series.get(this.data.datasets[i]) ?? !this.data.datasets[i].hidden }
  setDatasetVisibility(i, shows) { this.#series.set(this.data.datasets[i], shows) }
  getDataVisibility(i) { return !this.#hiddenSlices.has(i) }
  toggleDataVisibility(i) { this.#hiddenSlices.delete(i) || this.#hiddenSlices.add(i) }

  resize() { this.canvas.width = 600 }

  update() {
    const { data: { datasets }, options: { plugins: { legend } } } = this
    this.shown = Object.fromEntries(this.entries.filter(({ hidden }) => !hidden).map(({ text, index, datasetIndex }) =>
      [text, this.bySlice ? datasets.map(({ data }) => data[index]) : datasets[datasetIndex].data]))
    this.startedOver = datasets.filter((dataset) => !this.#drawnBefore.has(dataset)).map(({ label }) => label)
    datasets.forEach((dataset) => this.#drawnBefore.add(dataset))
    this.drawsItsLegend = legend === true || legend.display
  }

  destroy() {}
}
