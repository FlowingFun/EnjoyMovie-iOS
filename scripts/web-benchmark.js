// Run on a signed-in Enjoy Movie page in a local test browser.
// Uses only synthetic objects and the page's existing title comparison function.
(() => {
  if (typeof sameFilm !== 'function') throw new Error('Open the Enjoy Movie home page first')
  return [50, 500, 1500].map(count => {
    const movie = i => ({name: '影片' + i, year: '2024'})
    const titles = Array.from({length: count}, (_, i) => movie(count - i - 1))
    const keys = Array.from({length: 1000}, (_, i) => (7919 * i) % (2 * count))
    const probes = keys.map(movie)
    const times = []
    for (let round = 0; round < 10; round++) {
      const start = performance.now()
      const hits = probes.map(candidate => titles.some(entry => sameFilm(entry, candidate)))
      const ms = performance.now() - start
      if (hits.some((result, i) => result !== (keys[i] < count))) throw new Error('Unexpected title match')
      if (round > 0) times.push(ms)
    }
    return {count, medianMilliseconds: times.sort((a,b) => a-b)[4]}
  })
})()
