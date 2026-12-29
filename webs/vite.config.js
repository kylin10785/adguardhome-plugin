import { defineConfig } from 'vite'
import vue from '@vitejs/plugin-vue'

// 单文件打包：agh-v2.js + agh-v2.css，文件名固定不用 hash（ASUS httpd 静态服务）
export default defineConfig({
  plugins: [vue()],
  define: {
    'process.env.NODE_ENV': JSON.stringify('production'),
    __VUE_OPTIONS_API__: true,
    __VUE_PROD_DEVTOOLS__: false,
    __VUE_PROD_HYDRATION_MISMATCH_DETAILS__: false
  },
  build: {
    outDir: '../adguardhome/res/app',
    emptyOutDir: true,
    cssCodeSplit: false,
    assetsInlineLimit: 100000000,
    lib: {
      entry: 'src/main.js',
      name: 'AghV2',
      formats: ['iife'],
      fileName: () => 'agh-v2-1410.js'
    },
    rollupOptions: {
      output: {
        assetFileNames: 'agh-v2-1410.[ext]'
      }
    }
  }
})
