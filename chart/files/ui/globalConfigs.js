// Runtime settings the UPYOG UI reads at startup.
var globalConfigs = {
  getConfig: function (key) {
    return {
      STATE_LEVEL_TENANT_ID: "pg",
      ENABLE_SINGLEINSTANCE: false,
      DIGIT_HOME_URL: "https://upyog.niua.org/",
      // Public OAuth client id with an empty secret ("egov-user-client:"), the same in every install.
      JWT_TOKEN: "ZWdvdi11c2VyLWNsaWVudDo=",
    }[key];
  },
};
