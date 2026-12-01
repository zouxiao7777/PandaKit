function hexLab(hex) {
  const [r, g, b] = [1, 3, 5]
    .map((i) => parseInt(hex.slice(i, i + 2), 16) / 255)
    .map((n) => (n <= 0.04045 ? n / 12.92 : ((n + 0.055) / 1.055) ** 2.4))
  const f = (n) => (n > 216 / 24389 ? Math.cbrt(n) : ((24389 / 27) * n + 16) / 116)
  const x = f((0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047)
  const y = f(0.2126729 * r + 0.7151522 * g + 0.072175 * b)
  const z = f((0.0193339 * r + 0.119192 * g + 0.9503041 * b) / 1.08883)
  return [116 * y - 16, 500 * (x - y), 200 * (y - z)]
}

// Common color names are anchors. Choose the nearest one in the same Lab
// space used by the filament matcher, independently of the installed spools.
const colorName = (() => {
  const anchors = [
    ['000000','黑色','Black'],['38383C','炭灰','Charcoal'],['737779','灰色','Gray'],
    ['AEB6B9','银灰','Silver gray'],['D9DBDA','浅灰','Light gray'],['FFFFFF','白色','White'],
    ['FFF4DA','象牙白','Ivory'],['E2CCAA','米色','Beige'],['CFAB83','沙色','Sand'],
    ['703618','棕色','Brown'],['592519','深棕','Dark brown'],['AA683E','焦糖棕','Caramel'],
    ['FDAE77','杏色','Apricot'],['FFCAAF','浅桃色','Peach'],['FA6104','橙色','Orange'],
    ['DA8546','琥珀橙','Amber orange'],['FF8369','珊瑚色','Coral'],['BF4B32','砖红','Brick red'],
    ['FF0000','红色','Red'],['E92D37','红色','Red'],['8E202C','深红','Crimson'],['6D243F','酒红','Burgundy'],
    ['F6BACA','浅粉','Pale pink'],['F17F9B','粉色','Pink'],['EF58B7','玫粉','Rose pink'],
    ['D52A92','洋红','Magenta'],['F6D31D','黄色','Yellow'],['FFD981','浅金','Pale gold'],
    ['CC9D21','金黄','Gold'],['F3ECC0','奶油黄','Cream'],['8D9338','橄榄绿','Olive'],
    ['A8D73C','黄绿','Lime green'],['3A9F52','绿色','Green'],['1F633F','深绿','Forest green'],
    ['8FD7A9','薄荷绿','Mint'],['009A94','青绿','Teal'],['55D7D0','青色','Turquoise'],
    ['8DCEED','天蓝','Sky blue'],['358CC5','湖蓝','Azure'],['305CDD','蓝色','Blue'],
    ['192D62','藏蓝','Navy'],['6868B5','蓝紫','Blue violet'],['AA8ECF','淡紫','Lavender'],
    ['8442A7','紫色','Purple'],['512F66','深紫','Deep purple']
  ].map(([rgb,zh,en]) => ({lab:hexLab('#'+rgb),zh,en}))
  const cache = new Map()
  return (hex, english) => {
    if (!cache.has(hex)) {
      const lab = hexLab(hex)
      let best = anchors[0], minimum = Infinity
      for (const item of anchors) {
        const d = lab.reduce((s,x,i) => s + (x-item.lab[i])**2,0)
        if (d < minimum) { minimum = d; best = item }
      }
      cache.set(hex,best)
    }
    return cache.get(hex)[english ? 'en' : 'zh']
  }
})()
