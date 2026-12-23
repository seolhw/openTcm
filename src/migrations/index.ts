import * as migration_20250124_123929_init from './20250124_123929_init';
import * as migration_20250124_123958_composition_name_indexs from './20250124_123958_composition_name_indexs';
import * as migration_20250124_125657 from './20250124_125657';
import * as migration_20250124_125706 from './20250124_125706';
import * as migration_20250125_193602_search from './20250125_193602_search';
import * as migration_20250126_155042 from './20250126_155042';
import * as migration_20250316_144659 from './20250316_144659';
import * as migration_20250316_150050 from './20250316_150050';
import * as migration_20250316_192426 from './20250316_192426';
import * as migration_20250317_151918 from './20250317_151918';

import * as migration_20261223_110000_user_source from './20261223_110000_user_source';

import * as migration_20261223_110001_user_source_defaults from './20261223_110001_user_source_defaults';

import * as migration_20261223_112000_custom_source from './20261223_112000_custom_source';

export const migrations = [
  {
    up: migration_20250124_123929_init.up,
    down: migration_20250124_123929_init.down,
    name: '20250124_123929_init',
  },
  {
    up: migration_20250124_123958_composition_name_indexs.up,
    down: migration_20250124_123958_composition_name_indexs.down,
    name: '20250124_123958_composition_name_indexs',
  },
  {
    up: migration_20250124_125657.up,
    down: migration_20250124_125657.down,
    name: '20250124_125657',
  },
  {
    up: migration_20250124_125706.up,
    down: migration_20250124_125706.down,
    name: '20250124_125706',
  },
  {
    up: migration_20250125_193602_search.up,
    down: migration_20250125_193602_search.down,
    name: '20250125_193602_search',
  },
  {
    up: migration_20250126_155042.up,
    down: migration_20250126_155042.down,
    name: '20250126_155042',
  },
  {
    up: migration_20250316_144659.up,
    down: migration_20250316_144659.down,
    name: '20250316_144659',
  },
  {
    up: migration_20250316_150050.up,
    down: migration_20250316_150050.down,
    name: '20250316_150050',
  },
  {
    up: migration_20250316_192426.up,
    down: migration_20250316_192426.down,
    name: '20250316_192426',
  },
  {
    up: migration_20250317_151918.up,
    down: migration_20250317_151918.down,
    name: '20250317_151918'
  },
  { up: migration_20261223_110000_user_source.up, down: migration_20261223_110000_user_source.down, name: '20261223_110000_user_source' },
  { up: migration_20261223_110001_user_source_defaults.up, down: migration_20261223_110001_user_source_defaults.down, name: '20261223_110001_user_source_defaults' },
  { up: migration_20261223_112000_custom_source.up, down: migration_20261223_112000_custom_source.down, name: '20261223_112000_custom_source' },
];
