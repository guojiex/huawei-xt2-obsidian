/** Shared rendering for the recent and full changelog. Content is generated from changelog.json. */
import { ChangelogEntry } from '../model/ChangelogData';
import { Space, FontSize, Weight } from '../common/Tokens';

@Component
export struct ChangelogList {
  @Prop entries: ChangelogEntry[] = [];

  build() {
    // v2 .release-entry：条目 padding s4 0、条目间 1px 分隔线（末条无线）；字号 h4 --body/600、列表 --small
    Column() {
      ForEach(this.entries, (entry: ChangelogEntry, index: number) => {
        Column({ space: Space.s1 }) {
          Text('v' + entry.version + ' · ' + entry.title)
            .fontSize(FontSize.body1)
            .fontWeight(Weight.semibold)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
          Text(entry.date)
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
          ForEach(entry.changes, (change: string) => {
            Row({ space: Space.s1 }) {
              Text('·')
                .fontSize(FontSize.body2)
                .fontColor($r('app.color.text_secondary'))
              Text(change)
                .fontSize(FontSize.body2)
                .fontColor($r('app.color.text_secondary'))
                .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          }, (change: string) => change)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ top: Space.s4, bottom: Space.s4 })
        .border(index < this.entries.length - 1
          ? { width: { bottom: 1 }, color: $r('app.color.line') }
          : { width: 0 })
      }, (entry: ChangelogEntry) => entry.version)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
