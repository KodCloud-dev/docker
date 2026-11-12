<?php
// Run as the site owner after initialization, before PHP-FPM starts.
$url = rtrim(getenv('KODBOX_IMAGINARY_URL') ?: '', '/');
if ($url === '') exit(0);
chdir('/var/www/html');
if (!is_file('config/setting_user.php') || !is_file('plugins/fileThumb/app.php')) {
    fwrite(STDERR, "Imaginary: install Kodbox/fileThumb first, then restart app to configure.\n");
    exit(0);
}
require 'config/config.php';
require 'config/setting_user.php';
if (empty($config['database'])) {
    fwrite(STDERR, "Imaginary: database is not configured; restart app after installation.\n");
    exit(0);
}
// CLI bootstrap does not perform Application's database configuration step.
think_config(array_merge($config['databaseDefault'], $config['database']));
Cache::init();
CacheLock::init();
$GLOBALS['SHOW_OUT_EXCEPTION'] = true;
$model = Model('Plugin');
$settings = $model->getConfig('fileThumb');
$settings = array_merge($settings, array(
    'coverType' => 'imgnry', 'imgnryOpen' => '1',
    'imgnryHost' => $url, 'imgnryConc' => 10,
    'imgnryApiKey' => '', 'imgnryUrlKey' => '',
));
// Use the same health check as the plugin's administrator connection test.
require_once 'plugins/fileThumb/lib/KodImaginary.class.php';
$adapter = new class($settings) {
    private $settings;
    public function __construct($settings) { $this->settings = $settings; }
    public function getConfig() { return $this->settings; }
    public function log($message) { fwrite(STDERR, "Imaginary: ".$message."\n"); }
};
$api = new KodImaginary($adapter);
$healthy = false;
for ($attempt = 0; $attempt < 10; $attempt++) {
    if ($healthy = $api->status()) break;
    sleep(2);
}
if (!$healthy) {
    fwrite(STDERR, "Imaginary: health check failed for {$url}; configuration not changed.\n");
    exit(1);
}
$settings['imgnryStatus'] = 1;
$model->setConfig('fileThumb', $settings);
$model->changeStatus('fileThumb', 1);
$saved = $model->getConfig('fileThumb');
foreach ($settings as $key => $value) {
    if (!array_key_exists($key, $saved) || $saved[$key] != $value) {
        throw new RuntimeException('Imaginary: plugin configuration verification failed: '.$key);
    }
}
echo "Imaginary: fileThumb configured and health check passed ({$url}).\n";
